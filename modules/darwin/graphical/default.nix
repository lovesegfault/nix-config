{ flake, config, ... }:
let
  inherit (flake) self;
in
{
  home-manager.sharedModules = [
    self.homeModules.graphical-ghostty
    self.homeModules.graphical-vicinae
  ];

  homebrew = {
    greedyCasks = true;
    taps = [
      "1password/tap"
    ];
    casks = [
      "1password"
      "1password-cli"
      "aldente"
      "alt-tab"
      "appcleaner"
      "etcher"
      "chatgpt"
      "claude"
      "element"
      "firefox"
      "geekbench"
      "ghostty"
      "google-chrome"
      "languagetool-desktop"
      "launchcontrol"
      "lunar"
      "macs-fan-control"
      "roon"
      "signal"
      "spotify"
      "tailscale-app"
      "thaw"
      "vicinae"
      "visual-studio-code"
      "zoom"
    ];
    masApps = {
      "Keynote" = 361285480;
      "Magnet" = 441258766;
      "Noizio" = 928871589;
      "Numbers" = 361304891;
      "Pages" = 361309726;
      "Speedtest" = 1153157709;
      "The Clock" = 488764545;
      "The Unarchiver" = 425424353;
      "Xcode" = 497799835;
    };
  };

  security.pam.services.sudo_local.touchIdAuth = true;

  system = {
    # CustomUserPreferences would overwrite the entire AppleSymbolicHotKeys dict;
    # use -dict-add to surgically disable just Spotlight (id 64) so Vicinae can claim cmd+space.
    activationScripts.postActivation.text = ''
      printf 'disabling Spotlight ⌘Space for %s...\n' '${config.system.primaryUser}'
      sudo -u '${config.system.primaryUser}' /usr/bin/defaults write com.apple.symbolichotkeys AppleSymbolicHotKeys -dict-add 64 '<dict><key>enabled</key><false/></dict>'
      sudo -u '${config.system.primaryUser}' /System/Library/PrivateFrameworks/SystemAdministration.framework/Resources/activateSettings -u
    '';

    defaults = {
      NSGlobalDomain = {
        AppleInterfaceStyle = "Dark";
        AppleTemperatureUnit = "Celsius";
        InitialKeyRepeat = 25;
        KeyRepeat = 2;
        NSAutomaticSpellingCorrectionEnabled = false;
      };
      finder.QuitMenuItem = true;
      dock = {
        autohide = true;
        autohide-delay = 0.0;
        autohide-time-modifier = 0.0;
        mineffect = "scale";
        orientation = "left";
        show-recents = false;
      };
    };
    keyboard = {
      enableKeyMapping = true;
      remapCapsLockToEscape = true;
    };
  };
}
