{ config, ... }:
{
  networking.firewall = {
    allowedTCPPorts = [ 55000 ];
    allowedUDPPorts = [ 55000 ];
  };

  services.roon-server = {
    enable = true;
    openFirewall = true;
  };

  # Roon is proprietary and its ARC port is open to the internet, so give it as
  # little as it can run with. MemoryDenyWriteExecute is out because .NET JITs,
  # and ProcSubset=pid because ALSA needs /proc/asound.
  systemd.services.roon-server.serviceConfig = {
    # It can only write to its own state, and can't change the music.
    ProtectSystem = "strict";
    ProtectHome = true;
    PrivateTmp = true;
    InaccessiblePaths = [ "-/nix/state" ];
    TemporaryFileSystem = [ "/mnt:ro" ];
    BindReadOnlyPaths = [
      "/mnt/music"
      "/mnt/music-opus"
    ];

    # Sound cards only.
    DevicePolicy = "closed";
    DeviceAllow = [ "char-alsa rw" ];

    # It needs the LAN for endpoints and the internet for streaming, but jung's
    # place on the tailnet would let it reach every other host.
    IPAddressDeny = [
      "100.64.0.0/10"
      "fd7a:115c:a1e0::/48"
    ];
    RestrictAddressFamilies = [
      "AF_INET"
      "AF_INET6"
      "AF_NETLINK"
      "AF_UNIX"
    ];

    CapabilityBoundingSet = [ "" ];
    LockPersonality = true;
    NoNewPrivileges = true;
    ProtectClock = true;
    ProtectControlGroups = true;
    ProtectHostname = true;
    ProtectKernelLogs = true;
    ProtectKernelModules = true;
    ProtectKernelTunables = true;
    ProtectProc = "invisible";
    RemoveIPC = true;
    RestrictNamespaces = true;
    RestrictRealtime = true;
    RestrictSUIDSGID = true;
    SystemCallArchitectures = "native";
    SystemCallErrorNumber = "EPERM";
    SystemCallFilter = [
      "@system-service"
      "~@privileged"
    ];
  };

  users.groups.media.members = [ config.services.roon-server.user ];
}
