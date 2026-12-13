# NixOS configuration for hegel
{
  flake,
  config,
  lib,
  pkgs,
  ...
}:
let
  inherit (flake) inputs self;
in
{
  imports = [
    # Hardware modules from nixos-hardware
    inputs.nixos-hardware.nixosModules.common-cpu-amd
    inputs.nixos-hardware.nixosModules.common-cpu-amd-pstate
    inputs.nixos-hardware.nixosModules.common-gpu-amd
    inputs.nixos-hardware.nixosModules.common-pc-ssd

    # Internal modules via flake outputs
    self.nixosModules.default
    self.nixosModules.users-bemeurer
    self.nixosModules.hardware-efi
    self.nixosModules.hardware-fast-networking
    self.nixosModules.hardware-no-mitigations
    self.nixosModules.hardware-nvidia
    self.nixosModules.pam-limits
    self.nixosModules.hardware-secureboot
    self.nixosModules.services-blocky
    self.nixosModules.services-cloudflare-ddns
    self.nixosModules.services-grafana
    self.nixosModules.services-nginx
    self.nixosModules.services-oauth2
    self.nixosModules.services-prometheus
    self.nixosModules.services-jellyfin

    # Host-specific files
    ./disko.nix
    ./state.nix
    ./tpm-decrypt.nix
  ];

  # Host-specific home-manager user config
  home-manager.users.bemeurer.imports = [ self.homeModules.music ];

  # Platform
  nixpkgs.hostPlatform = "x86_64-linux";

  # Host-specific configuration
  boot = {
    kernelModules = [ "kvm-amd" ];
    kernelPackages = pkgs.linuxPackages_6_18;
    kernelParams = [ "rfkill.default_state=0" ];
    lanzaboote.pkiBundle = lib.mkForce "/var/lib/sbctl";
    zfs = {
      package = pkgs.zfs_2_4;
      # Single-attached pool: keep force-import. A non-forced import that
      # failed would strand the box in the initrd, which is doubly painful
      # behind Secure Boot (the cmdline can't be edited to add zfs_force=1).
      forceImportRoot = true;
    };
  };

  console.font = "ter-v28n";

  environment.systemPackages = with pkgs; [
    dig
    smartmontools
    config.boot.zfs.package
  ];

  # agenix-rekey host pubkey
  age.rekey.hostPubkey = ./age.pub;

  networking = {
    hostId = "65618eec";
    hostName = "hegel";
  };

  nix = {
    gc = {
      automatic = true;
      options = "-d";
    };
    settings = {
      max-jobs = lib.mkForce 12;
      system-features = [
        "benchmark"
        "nixos-test"
        "big-parallel"
        "kvm"
        "gccarch-znver5"
      ];
    };
  };

  services = {
    avahi = {
      enable = true;
      nssmdns4 = true;
      settings.publish = {
        disable-publishing = false;
        publish-addresses = true;
      };
    };
    chrony = {
      enable = true;
      servers = [
        "time.nist.gov"
        "time.cloudflare.com"
        "time.google.com"
        "tick.usnogps.navy.mil"
      ];
      extraConfig = ''
        allow 10.0.0.0/24
        allow fc00::/7
        allow fe80::/10
      '';
    };
    jellyfin = {
      hardwareAcceleration = {
        enable = true;
        device = "/dev/dri/renderD129";
        type = "nvenc";
      };
      transcoding = {
        enableHardwareEncoding = true;
        enableToneMapping = true;
        hardwareDecodingCodecs = {
          h264 = true;
          hevc = true;
          av1 = true;
          vp8 = true;
          vp9 = true;
        };
        hardwareEncodingCodecs = {
          hevc = true;
          av1 = true;
        };
      };
    };
    nginx.resolver.addresses = [ "127.0.0.1:5335" ];
    fwupd.enable = true;
    smartd.enable = true;
    tailscale = {
      useRoutingFeatures = "server";
      extraSetFlags = [ "--advertise-routes=10.0.0.0/23" ];
    };

    zfs = {
      autoScrub = {
        enable = true;
        interval = "weekly";
      };
      trim = {
        enable = true;
        interval = "weekly";
      };
    };
    unbound.settings.server.access-control = [ "10.0.0.0/24 allow" ];
  };

  systemd.network.networks.eth0 = {
    DHCP = "yes";
    matchConfig.MACAddress = "bc:fc:e7:eb:17:d4";
    networkConfig.IPv6AcceptRA = true;
    dhcpV4Config.RouteMetric = 10;
    ipv6AcceptRAConfig.RouteMetric = 10;
  };

  time.timeZone = "America/New_York";

  users.groups.media = {
    gid = 999;
    members = [
      "bemeurer"
      config.services.syncthing.user
      config.services.jellyfin.user
    ];
  };

  virtualisation = {
    containers = {
      containersConf.settings.containers.annotations = [ "run.oci.keep_original_groups=1" ];
      # Rootful only: rootless podman can't write to these paths or use the
      # ZFS driver, and fails outright if it's given them.
      storage.rootful.settings.storage = {
        driver = "zfs";
        graphroot = "/var/lib/containers/storage";
        runroot = "/run/containers/storage";
      };
    };
    oci-containers.backend = "podman";
    podman = {
      enable = true;
      extraPackages = with pkgs; [ zfs ];
    };
  };
}
