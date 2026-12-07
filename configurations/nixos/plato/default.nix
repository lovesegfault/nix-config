# NixOS configuration for plato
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

    # Internal modules via flake outputs
    self.nixosModules.default
    self.nixosModules.users-bemeurer
    self.nixosModules.hardware-efi
    self.nixosModules.hardware-fast-networking
    self.nixosModules.hardware-zfs
    self.nixosModules.pam-limits
    self.nixosModules.services-cloudflare-ddns
    self.nixosModules.services-nginx
    self.nixosModules.services-oauth2
    self.nixosModules.services-unbound
    self.nixosModules.services-syncthing
    self.nixosModules.services-jellyfin
    self.nixosModules.services-kavita

    # Host-specific files
    ./disko.nix
    ./state.nix
    ./transmission.nix
  ];

  # Host-specific home-manager config
  home-manager.users.bemeurer.imports = [ self.homeModules.music ];

  # Platform
  nixpkgs.hostPlatform = "x86_64-linux";

  # Host-specific configuration
  boot = {
    initrd = {
      availableKernelModules = [
        "xhci_pci"
        "ahci"
        "nvme"
        "sd_mod"
      ];
      systemd = {
        services.rollback = {
          description = "Rollback root filesystem to a pristine state on boot";
          wantedBy = [ "initrd.target" ];
          after = [ "zfs-import-zroot.service" ];
          before = [ "sysroot.mount" ];
          path = with pkgs; [ zfs ];
          unitConfig.DefaultDependencies = "no";
          serviceConfig.Type = "oneshot";
          script = ''
            zfs rollback -r zroot/local/root@blank && echo "  >> >> rollback complete << <<"
          '';
        };
      };
    };
    kernelModules = [ "kvm-amd" ];
    zfs.requestEncryptionCredentials = lib.mkForce [ ];
  };

  environment.systemPackages = with pkgs; [
    dig
    smartmontools
  ];

  # agenix-rekey host pubkey
  age.rekey.hostPubkey = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIDMExNPuG3+sl9qozno4cTmPEJSH8GGhoaReQsnpFaih";

  networking = {
    # The fwdrop jail below reads these.
    firewall.logRefusedConnections = true;
    hostId = "e4c9bd10";
    hostName = "plato";
  };

  nix = {
    gc = {
      automatic = true;
      options = "-d";
    };
    settings = {
      max-substitution-jobs = 96;
      system-features = [
        "benchmark"
        "nixos-test"
        "big-parallel"
        "kvm"
        "gccarch-znver3"
      ];
    };
  };

  security.acme.certs."stash.${config.networking.hostName}.meurer.org" = { };

  environment.etc."fail2ban/filter.d/fwdrop.conf".text = ''
    [Definition]
    failregex = ^.*refused connection: IN=.*SRC=<ADDR> DST=.*$
    journalmatch = _TRANSPORT=kernel
  '';

  services = {
    chrony = {
      enable = true;
      servers = [
        "time.nist.gov"
        "time.cloudflare.com"
        "time.google.com"
        "tick.usnogps.navy.mil"
      ];
    };
    nginx = {
      resolver.addresses = [ "127.0.0.1:53" ];
      resolver.ipv6 = false;
      virtualHosts."stash.${config.networking.hostName}.meurer.org" = {
        useACMEHost = "stash.${config.networking.hostName}.meurer.org";
        kTLS = true;
        forceSSL = true;
        locations."/" = {
          proxyPass = "http://127.0.0.1:9999";
          proxyWebsockets = true;
        };
      };
    };
    fail2ban = {
      enable = true;
      bantime = "6min";
      ignoreIP = [
        "127.0.0.1/8"
        "::1"
        "100.64.0.0/10" # tailnet
        "fd7a:115c:a1e0::/48" # tailnet
      ];
      banaction = "nftables[type=allports]";
      bantime-increment = {
        enable = true;
        formula = "ban.Time * math.exp(float(ban.Count+1)*banFactor)/math.exp(1*banFactor)";
        maxtime = "1week";
        rndtime = "10m";
        overalljails = true;
      };
      extraPackages = [
        pkgs.ipset
        pkgs.nftables
      ];
      # By default fail2ban opens the journal files that exist when it starts,
      # and dies for good if one is gone after a rotation. With rotated=1 it
      # follows the journal as a whole.
      jails.DEFAULT.settings.backend = lib.mkForce "systemd[rotated=1]";
      jails.fwdrop.settings = {
        enabled = true;
        filter = "fwdrop";
        findtime = "1h";
        maxretry = "3";
      };
    };
    fwupd.enable = true;
    oauth2-proxy.email.domains = [ "gmail.com" ];
    oauth2-proxy.nginx.virtualHosts."stash.${config.networking.hostName}.meurer.org" = { };
    smartd.enable = true;
    syncthing.settings.folders.music = {
      devices = [ "jung" ];
      path = "/mnt/music";
      type = "sendonly";
    };
    zfs = {
      autoScrub.pools = [
        "zroot"
        "zdata"
      ];
      autoSnapshot = {
        enable = true;
        flags = "-k -p --utc";
      };
    };
  };

  systemd.network.networks = {
    eth0 = {
      enable = false;
      matchConfig.MACAddress = "58:11:22:c4:49:a9";
      DHCP = "yes";
    };
    eth1 = {
      matchConfig.MACAddress = "6c:b3:11:08:50:54";
      DHCP = "ipv4";
      address = [ "2a01:4f8:2b02:310::2/64" ];
      routes = [ { Gateway = "fe80::1"; } ];
    };
  };

  time.timeZone = "Etc/UTC";

  users.groups.media.members = [
    "bemeurer"
    config.services.syncthing.user
    config.services.jellyfin.user
    config.services.kavita.user
  ];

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
