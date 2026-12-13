# Shared home-manager configuration for all platforms
# External modules (impermanence, nix-index-database, nixvim, stylix) are imported in configurations/
{
  flake,
  lib,
  osConfig ? null,
  pkgs,
  ...
}:
let
  inherit (flake) self;
  # When integrated with NixOS/Darwin, osConfig is the parent system config
  # When standalone, osConfig is null
  isIntegrated = osConfig != null;
in
{
  imports = with self.homeModules; [
    bash
    btop
    dev
    fish
    git
    htop
    neovim
    ssh
    starship
    television
    tmux
    xdg
    zsh
  ];

  # XXX: Manually enabled in the graphic module
  dconf.enable = false;

  home = {
    stateVersion = lib.mkDefault "25.11";
    sessionPath = [
      "$HOME/.local/bin"
    ];
    sessionVariables.NIXPKGS_ALLOW_UNFREE = "1";
    packages = lib.filter (lib.meta.availableOn pkgs.stdenv.hostPlatform) (
      with pkgs;
      [
        ccinit
        mosh
        nix-closure-size
        nix-output-monitor
        rsync
        truecolor-check
      ]
    );
    shellAliases = {
      cat = "bat";
      cls = "clear";
      l = "ls";
      la = "ls --all";
      ls = "eza --binary --header --long";
      man = "batman";
    };
  };

  programs = {
    atuin = {
      enable = true;
      settings.auto_sync = false;
      flags = [ "--disable-up-arrow" ];
    };
    bat = {
      enable = true;
      extraPackages = with pkgs.bat-extras; [ batman ];
    };
    eza.enable = true;
    fastfetch.enable = true;
    fd.enable = true;
    fzf = {
      enable = true;
      # atuin owns Ctrl-R (its integration is sourced after fzf's, and only
      # --disable-up-arrow is set above). Drop fzf's competing binding so
      # home-manager stops warning about the conflict.
      historyWidget.command = "";
    };
    gpg.enable = true;
    jq.enable = true;
    nh = {
      enable = true;
      flake = "git+https://github.com/lovesegfault/nix-config";
    };
    nix-index.enable = true;
    ripgrep.enable = true;
    zoxide.enable = true;
  };

  stylix.targets = {
    # Only enable GNOME/GTK when integrated with NixOS (not standalone home-manager)
    gnome.enable = isIntegrated && pkgs.stdenv.hostPlatform.isLinux;
    gtk.enable = isIntegrated && pkgs.stdenv.hostPlatform.isLinux;
    kde.enable = lib.mkDefault false;
    # stylix's river and rofi targets set renamed options, and neither program
    # is used anywhere, so keep the targets off.
    river.enable = false;
    rofi.enable = false;
    xfce.enable = lib.mkDefault false;
  };

  xdg.configFile."nixpkgs/config.nix".text = "{ allowUnfree = true; }";
}
