{
  # Made on the host with `age-keygen -pq`; its public half is in age.pub.
  age.identityPaths = [ "/nix/state/etc/age/key" ];

  environment.persistence."/nix/state" = {
    directories = [
      "/var/lib/chrony"
      "/var/lib/containers"
      "/var/lib/fwupd"
      "/var/lib/fail2ban"
      "/var/lib/nixos"
      "/var/lib/sshguard"
      "/var/lib/tailscale"
      "/var/log"
    ];
    files = [
      "/etc/machine-id"
      "/etc/ssh/ssh_host_ed25519_key"
      "/etc/ssh/ssh_host_ed25519_key.pub"
      "/etc/ssh/ssh_host_mldsa44_ed25519_key"
      "/etc/ssh/ssh_host_mldsa44_ed25519_key.pub"
      "/etc/ssh/ssh_host_rsa_key"
      "/etc/ssh/ssh_host_rsa_key.pub"
    ];
    users.bemeurer.directories = [
      ".cache/nvim"
      ".cache/zsh"
      ".config/beets"
      ".config/rclone"
      ".local/share/atuin"
      ".local/share/bash"
      ".local/share/direnv"
      ".local/share/nvim"
      ".local/share/zsh"
      "src"
      "tmp"
      "opt"
      "doc"
    ];
  };
}
