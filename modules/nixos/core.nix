{
  config,
  flake,
  lib,
  pkgs,
  ...
}:
let
  inherit (flake) self;
in
{
  imports = with self.nixosModules; [
    aspell
    common
    nix
    nixpkgs
    registry
    resolved
    theme
    tmux
  ];

  environment.systemPackages = with pkgs; [
    man-pages
    ghostty.terminfo
  ];

  age.secrets.rootPassword.rekeyFile = lib.mkDefault (
    self + "/secrets/${config.networking.hostName}-root-password.age"
  );

  boot = {
    kernelParams = [ "log_buf_len=10M" ];
    tmp.useTmpfs = lib.mkDefault true;
  };

  console = {
    font = lib.mkDefault "ter-v24n";
    keyMap = lib.mkDefault "us";
    packages = with pkgs; [ terminus_font ];
  };

  hardware.enableRedistributableFirmware = lib.mkDefault true;

  i18n.defaultLocale = "en_US.UTF-8";

  networking = {
    firewall = {
      checkReversePath = "loose";
      trustedInterfaces = [ "tailscale0" ];
      allowedUDPPorts = [ config.services.tailscale.port ];
    };
    nftables.enable = lib.mkDefault true;
    useDHCP = false;
    useNetworkd = true;
    wireguard.enable = true;
  };

  nix.settings = {
    download-buffer-size = lib.mkDefault 268435456; # 256MiB
    max-substitution-jobs = lib.mkDefault 32;
  };

  powerManagement.cpuFreqGovernor = lib.mkDefault "performance";

  security = {
    pam.services.sudo.u2fAuth = true;
    polkit.enable = true;
    sudo-rs = {
      enable = true;
      wheelNeedsPassword = lib.mkDefault false;
    };
  };

  services = {
    dbus.implementation = "broker";
    openssh = {
      enable = true;
      hostKeys = [
        {
          type = "mldsa44-ed25519";
          path = "/etc/ssh/ssh_host_mldsa44_ed25519_key";
        }
        # Clients that haven't learned the ML-DSA key yet still need these, and
        # agenix decrypts with the ed25519 one.
        {
          type = "ed25519";
          path = "/etc/ssh/ssh_host_ed25519_key";
        }
        {
          type = "rsa";
          bits = 4096;
          path = "/etc/ssh/ssh_host_rsa_key";
        }
      ];
      settings = {
        # Post-quantum hybrids only, so a session can't fall back to a key
        # exchange that can be recorded now and decrypted later.
        KexAlgorithms = [
          "mlkem768x25519-sha256"
          "sntrup761x25519-sha512"
          "sntrup761x25519-sha512@openssh.com"
        ];
        PermitRootLogin = lib.mkDefault "no";
        PasswordAuthentication = false;
        KbdInteractiveAuthentication = false;
      };
    };
    tailscale.enable = true;
    fwupd.daemonSettings.EspLocation = config.boot.loader.efi.efiSysMountPoint;
  };

  # stylix's kmscon target sets the removed services.kmscon.fonts option;
  # kmscon isn't used on any host, so keep the target off.
  stylix.targets.kmscon.enable = false;

  system.stateVersion = lib.mkDefault "25.11";

  systemd = {
    oomd = {
      enable = true;
      enableRootSlice = true;
      enableUserSlices = true;
    };
    network.wait-online.anyInterface = true;
  };

  users = {
    mutableUsers = false;
    users.root.hashedPasswordFile = config.age.secrets.rootPassword.path;
  };
}
