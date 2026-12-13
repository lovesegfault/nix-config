# Shared nix settings for NixOS and Darwin
{
  config,
  lib,
  pkgs,
  ...
}:
let
  inherit (pkgs.stdenv.hostPlatform) isDarwin;
in
{
  # TODO: Remove once nixpkgs has Nix 2.36.1.
  assertions = [
    {
      assertion =
        lib.versionOlder pkgs.curl.version "8.24" || lib.versionAtLeast config.nix.package.version "2.36.1";
      message = ''
        Nix ${config.nix.package.version} can hang forever on downloads with curl ${pkgs.curl.version}.
        c.f. https://github.com/NixOS/nix/pull/17010
      '';
    }
  ];

  nix = lib.mkMerge [
    {
      package = pkgs.nixVersions.latest;
      settings = {
        allowed-users = [ "@wheel" ];
        build-users-group = "nixbld";
        builders-use-substitutes = true;
        trusted-users = [
          "root"
          "@wheel"
        ];
        substituters = [
          "https://nix-config.cachix.org"
          "https://nix-community.cachix.org"
        ];
        trusted-public-keys = [
          "nix-config.cachix.org-1:Vd6raEuldeIZpttVQfrUbLvXJHzzzkS0pezXCVVjDG4="
          "nix-community.cachix.org-1:mB9FSh9qf2dCimDSUo8Zy7bkq5CX+/rkCWyvRCYg3Fs="
        ];
        cores = 0;
        max-jobs = "auto";
        experimental-features = [
          "flakes"
          "nix-command"
        ];
        connect-timeout = 5;
        http-connections = 32;
        http3 = true;
        flake-registry = "/etc/nix/registry.json";
        always-allow-substitutes = true;
      };

      distributedBuilds = true;
      extraOptions = ''
        !include tokens.conf
      '';
    }

    # NixOS-specific (use optionalAttrs to avoid defining non-existent options)
    (lib.optionalAttrs (!isDarwin) {
      settings = {
        auto-optimise-store = true;
        sandbox = true;
      };
      channel.enable = false;
      daemonCPUSchedPolicy = "batch";
      daemonIOSchedPriority = 5;
      optimise = {
        automatic = true;
        dates = [ "03:00" ];
      };
    })

    # Darwin-specific (use optionalAttrs to avoid defining non-existent options)
    (lib.optionalAttrs isDarwin {
      settings = {
        # Causes annoying "cannot link ... to ...: File exists" errors on Darwin
        auto-optimise-store = false;
        # Not "true", which refuses to build packages that bring their own sandbox
        # profile, like marksman.
        sandbox = "relaxed";
      };
      daemonIOLowPriority = false;
    })
  ];
}
