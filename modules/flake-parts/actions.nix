# CI workflow definition using actions.nix
{
  inputs,
  self,
  lib,
  flake-parts-lib,
  ...
}:
let
  # Platform mappings: Nix system -> GitHub runner
  platforms = {
    x86_64-linux.os = "ubuntu-24.04";
    aarch64-linux.os = "ubuntu-22.04-arm";
    aarch64-darwin = {
      os = "macos-15";
      equivalentLinuxPlatform = "aarch64-linux";
    };
  };

  # Build matrix entry from configuration (autodiscovery)
  # Returns data in the exact shape needed for GitHub Actions matrix
  mkHostInfo =
    kind: name: cfg:
    let
      platform = cfg.pkgs.stdenv.hostPlatform.system;
      platformInfo = platforms.${platform} or null;
    in
    lib.optionalAttrs (platformInfo != null) (
      {
        inherit name;
        hostPlatform = platform;
        runsOn = platformInfo.os;
        attr =
          if kind == "nixos" then
            "nixosConfigurations.${name}.config.system.build.toplevel"
          else if kind == "darwin" then
            "darwinConfigurations.${name}.config.system.build.toplevel"
          else
            "homeConfigurations.${name}.activationPackage";
      }
      // lib.optionalAttrs (kind == "darwin") rec {
        inherit (platformInfo) equivalentLinuxPlatform;
        equivalentLinuxRunner = platforms.${equivalentLinuxPlatform}.os;
        linuxBuilderAttr = "darwinConfigurations.${name}.config.nix.linux-builder.package.nixosConfig.system.build.toplevel";
      }
    );

  # Autodiscover all hosts and filter out unsupported platforms
  nixosHosts = lib.filter (h: h != { }) (
    lib.mapAttrsToList (mkHostInfo "nixos") (self.nixosConfigurations or { })
  );
  darwinHosts = lib.filter (h: h != { }) (
    lib.mapAttrsToList (mkHostInfo "darwin") (self.darwinConfigurations or { })
  );
  homeHosts = lib.filter (h: h != { }) (
    lib.mapAttrsToList (mkHostInfo "home") (self.homeConfigurations or { })
  );

  # GitHub Actions references - all versions consolidated here for Renovate
  actions = {
    alls-green = "re-actors/alls-green@b5b5b37504aa4183270bd3d855c52a67f212be35"; # v1.3.0
    automerge = "peter-evans/enable-pull-request-automerge@a660677d5469627102a1c1e11409dd063606628d"; # v3.0.0
    cache = "actions/cache@55cc8345863c7cc4c66a329aec7e433d2d1c52a9"; # v6.1.0
    cachix = "cachix/cachix-action@982fc1dcbd6f7b2fc2fffb14df5755bd482f4a1d"; # v18
    checkout = "actions/checkout@3d3c42e5aac5ba805825da76410c181273ba90b1"; # v7.0.1
    download-artifact = "actions/download-artifact@9000827ccba6bdab643e8b6fd33ac0654aef8333"; # v8.0.2
    nix-installer = "DeterminateSystems/nix-installer-action@3138316df39ed29be04236d7ffc686fa525866aa"; # v23
    upload-artifact = "actions/upload-artifact@cf430e030ddbb5b0abf93d22962f4752f3646cd9"; # v7.0.2
  };

  # Reusable step definitions
  steps = {
    checkout = {
      uses = actions.checkout;
      "with".persist-credentials = false;
    };

    nixInstaller = {
      uses = actions.nix-installer;
      "with".extra-conf = ''
        accept-flake-config = true
        always-allow-substitutes = true
        builders-use-substitutes = true
        max-jobs = auto
      '';
    };

    nixCache = {
      uses = actions.cache;
      "with" = {
        path = "~/.cache/nix";
        key = "nix-eval-\${{ runner.os }}-\${{ runner.arch }}-\${{ hashFiles('flake.lock') }}";
        restore-keys = "nix-eval-\${{ runner.os }}-\${{ runner.arch }}-";
      };
    };

    cachix = {
      uses = actions.cachix;
      "with" = {
        name = "nix-config";
        authToken = "\${{ secrets.CACHIX_AUTH_TOKEN }}";
        extraPullNames = "nix-community";
      };
    };

    # Helper to create nix-fast-build step for a given attribute expression
    nix-fast-build = flakeAttr: {
      name = "nix-fast-build";
      run = "nix run '${flakeRef}#nix-fast-build' -- --no-nom --skip-cached --retries=3 --option accept-flake-config true --flake='${flakeRef}#${flakeAttr}'";
    };
  };

  # Common setup steps for build jobs
  setupSteps = [
    steps.checkout
    steps.nixInstaller
    steps.nixCache
    steps.cachix
  ];

  # Platforms to run flake check/show on (derived from all hosts)
  checkPlatforms =
    let
      allHosts = nixosHosts ++ darwinHosts ++ homeHosts;
      hostPlatforms = lib.unique (map (h: h.hostPlatform) allHosts);
    in
    map (p: {
      platform = p;
      inherit (platforms.${p}) os;
    }) hostPlatforms;

  # ?shallow=1 keeps nix from computing revCount, which it cannot derive from
  # actions/checkout's depth-1 clone ("is a shallow Git repository, so
  # 'revCount' is not available"). Nothing here consumes revCount, so this is
  # cheaper than fetching full history in every job.
  flakeRef = "git+file:.?shallow=1";
in
{
  imports = [ inputs.actions-nix.flakeModules.default ];

  # actions.nix feeds this option's value back in as a definition, including the
  # alias for `defaultValues`'s old name, and then warns that we used it.
  options.flake = flake-parts-lib.mkSubmoduleOptions {
    actions-nix = lib.mkOption { apply = value: removeAttrs value [ "defaults" ]; };
  };

  config.flake.actions-nix = {
    pre-commit.enable = true;

    defaultValues.jobs = {
      timeout-minutes = 60;
      runs-on = "ubuntu-24.04";
    };

    workflows = {
      ".github/workflows/ci.yaml" = {
        name = "ci";

        on = {
          push.branches = [
            "master"
            "try"
          ];
          pull_request = { };
          workflow_dispatch = { };
        };

        concurrency = {
          group = "ci-\${{ github.head_ref || github.ref_name }}";
          cancel-in-progress = "\${{ github.event_name == 'pull_request' }}";
        };

        # Minimal permissions for security - this workflow only needs to read code
        permissions = { };

        jobs = {
          # Flake check on all platforms
          flake-check = {
            name = "flake check (\${{ matrix.systems.platform }})";
            environment = "ci";
            strategy = {
              fail-fast = false;
              matrix.systems = checkPlatforms;
            };
            runs-on = "\${{ matrix.systems.os }}";
            steps = setupSteps ++ [
              {
                name = "nix flake check";
                run = "nix flake check '${flakeRef}'";
              }
              {
                name = "nix flake show";
                run = "nix flake show '${flakeRef}'";
              }
            ];
          };

          # Build hosts directly (NixOS + home-manager on any platform)
          build = {
            name = "\${{ matrix.attrs.name }} (\${{ matrix.attrs.hostPlatform }})";
            environment = "ci";
            # riemann's vendor kernel isn't in any public cache, and compiling it
            # on the 4-core ARM runner takes longer than the default hour.
            timeout-minutes = 360;
            strategy = {
              fail-fast = false;
              matrix.attrs = nixosHosts ++ homeHosts;
            };
            runs-on = "\${{ matrix.attrs.runsOn }}";
            steps = setupSteps ++ [ (steps.nix-fast-build "\${{ matrix.attrs.attr }}") ];
          };

          # Final check job - aggregates all results
          check = {
            runs-on = "ubuntu-24.04";
            needs = [
              "flake-check"
              "build"
              "build-linux-builder"
              "build-darwin-host"
            ];
            "if" = "always()";
            steps = [
              {
                uses = actions.alls-green;
                "with" = {
                  jobs = "\${{ toJSON(needs) }}";
                  allowed-skips = "build-linux-builder, build-darwin-host";
                };
              }
            ];
          };
        }
        // (lib.optionalAttrs (lib.length darwinHosts > 0) {
          # Build linux-builder for nix-darwin hosts (cross-compile on Linux)
          build-linux-builder = {
            name = "linux-builder for \${{ matrix.attrs.name }} (\${{ matrix.attrs.equivalentLinuxPlatform }})";
            environment = "ci";
            strategy = {
              fail-fast = false;
              matrix.attrs = darwinHosts;
            };
            runs-on = "\${{ matrix.attrs.equivalentLinuxRunner }}";
            steps = setupSteps ++ [ (steps.nix-fast-build "\${{ matrix.attrs.linuxBuilderAttr }}") ];
          };

          # Build nix-darwin hosts (after linux-builder)
          build-darwin-host = {
            name = "\${{ matrix.attrs.name }} (\${{ matrix.attrs.hostPlatform }})";
            environment = "ci";
            needs = [ "build-linux-builder" ];
            strategy = {
              fail-fast = false;
              matrix.attrs = darwinHosts;
            };
            runs-on = "\${{ matrix.attrs.runsOn }}";
            steps = setupSteps ++ [ (steps.nix-fast-build "\${{ matrix.attrs.attr }}") ];
          };
        });
      };

      # Regenerate workflows for Renovate PRs or manual trigger
      ".github/workflows/regenerate-workflows.yaml" = {
        name = "regenerate-workflows";

        on = {
          pull_request.paths = [
            "modules/flake-parts/actions.nix"
            "flake.lock"
          ];
          workflow_dispatch = { };
        };

        permissions = { };

        jobs = {
          # This runs code from flake inputs that nobody has reviewed yet, so it
          # gets no secrets, and only hands a patch to the job that has them.
          render = {
            runs-on = "ubuntu-24.04";
            # Only run for Renovate PRs or manual dispatch
            "if" = "github.actor == 'renovate[bot]' || github.event_name == 'workflow_dispatch'";
            steps = [
              (
                steps.checkout
                // {
                  "with" = steps.checkout."with" // {
                    ref = "\${{ github.head_ref || github.ref_name }}";
                  };
                }
              )
              steps.nixInstaller
              steps.nixCache
              {
                name = "Regenerate workflows";
                run = ''
                  nix run '${flakeRef}#render-workflows'
                  git add --intent-to-add .github/workflows/
                  git diff -- .github/workflows/ > "$RUNNER_TEMP/workflows.patch"
                '';
              }
              {
                uses = actions.upload-artifact;
                "with" = {
                  name = "workflows";
                  path = "\${{ runner.temp }}/workflows.patch";
                  if-no-files-found = "error";
                };
              }
            ];
          };

          push = {
            runs-on = "ubuntu-24.04";
            environment = "renovate";
            needs = [ "render" ];
            steps = [
              (
                steps.checkout
                // {
                  "with" = {
                    ref = "\${{ github.head_ref || github.ref_name }}";
                    token = "\${{ secrets.PAT }}";
                    fetch-depth = 2;
                  };
                }
              )
              {
                uses = actions.download-artifact;
                "with" = {
                  name = "workflows";
                  path = "\${{ runner.temp }}";
                };
              }
              # A patch that could change anything else could add a workflow that
              # reads this job's secrets.
              {
                name = "Apply the patch if it only updates pinned actions";
                run = ''
                  workflows() {
                    git ls-files -z .github/workflows/ | xargs -0 sed -E 's/@[0-9a-f]{40}$/@/'
                  }
                  before="$(workflows)"
                  git apply --allow-empty --index --include='.github/workflows/*' "$RUNNER_TEMP/workflows.patch"
                  if [ "$before" != "$(workflows)" ]; then
                    echo "::error::The patch does more than update pinned actions. Run 'nix run .#render-workflows' locally and review it."
                    exit 1
                  fi
                '';
              }
              {
                name = "Amend commit with regenerated workflows";
                run = ''
                  git config user.name "hatesegfault"
                  git config user.email "bernardo+hatesegfault@meurer.org"
                  git diff --staged --quiet || git commit --amend --no-edit
                  git push --force-with-lease
                '';
              }
              {
                uses = actions.automerge;
                "with" = {
                  token = "\${{ secrets.PAT }}";
                  pull-request-number = "\${{ github.event.pull_request.number }}";
                  merge-method = "rebase";
                };
              }
            ];
          };
        };
      };
    };
  };
}
