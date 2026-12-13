# Roon is proprietary and ARC leaves one of its ports open to the internet, so
# it gets a VM to itself. The VM is a separate machine on the IoT VLAN: jung
# tags its traffic so it can't pick another, and it isn't on the tailnet.
#
# There's no way to log into it. Its journal goes to microvm@roon.service's, and
# Roon's own logs are in /nix/state/var/lib/roon-server.
{ config, flake, ... }:
let
  inherit (flake) inputs;

  state = "/nix/state/var/lib/roon-server";
  music = "/mnt/music";

  # Who owns the files in ${state}.
  uid = 986;
  gid = 978;

  guest =
    { modulesPath, ... }:
    let
      mac = "52:6f:6f:6e:00:01";
    in
    {
      imports = [ "${modulesPath}/profiles/headless.nix" ];

      microvm = {
        hypervisor = "cloud-hypervisor";
        vcpu = 4;
        mem = 8192;
        machineId = "076a3e3d-8cba-433b-a596-bb99d77ec2ac";
        # How it tells systemd on jung that it's done booting.
        vsock.cid = 3;
        interfaces = [
          {
            type = "macvtap";
            id = "vm-roon";
            inherit mac;
            macvtap = {
              link = "iot";
              mode = "bridge";
            };
          }
        ];
        shares = [
          {
            proto = "virtiofs";
            tag = "state";
            source = state;
            mountPoint = "/var/lib/roon-server";
          }
          {
            proto = "virtiofs";
            tag = "music";
            source = music;
            # Roon's database refers to the music by path.
            mountPoint = music;
            readOnly = true;
          }
        ];
      };

      networking = {
        firewall = {
          allowedTCPPorts = [ 55000 ]; # ARC
          allowedUDPPorts = [
            5353 # mDNS
            55000 # ARC
          ];
        };
        nftables.enable = true;
        useDHCP = false;
        useNetworkd = true;
      };

      systemd.network.networks."10-lan" = {
        matchConfig.MACAddress = mac;
        DHCP = "yes";
        # So the router can give it a fixed address by MAC.
        dhcpV4Config.ClientIdentifier = "mac";
      };

      services = {
        journald.settings.Journal = {
          ForwardToConsole = true;
          MaxLevelConsole = "info";
          TTYPath = "/dev/ttyS0";
        };
        resolved.settings.Resolve = {
          LLMNR = "false";
          MulticastDNS = "false";
        };
        roon-server = {
          enable = true;
          openFirewall = true;
        };
      };

      # Keep it unprivileged inside the VM, too. MemoryDenyWriteExecute is out
      # because .NET JITs.
      systemd.services.roon-server.serviceConfig = {
        CapabilityBoundingSet = [ "" ];
        LockPersonality = true;
        NoNewPrivileges = true;
        PrivateDevices = true;
        PrivateTmp = true;
        ProtectClock = true;
        ProtectControlGroups = true;
        ProtectHome = true;
        ProtectHostname = true;
        ProtectKernelLogs = true;
        ProtectKernelModules = true;
        ProtectKernelTunables = true;
        ProtectProc = "invisible";
        ProtectSystem = "strict";
        RestrictAddressFamilies = [
          "AF_INET"
          "AF_INET6"
          "AF_NETLINK"
          "AF_UNIX"
        ];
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

      system = { inherit (config.system) stateVersion; };
      time = { inherit (config.time) timeZone; };

      users = {
        allowNoPasswordLogin = true;
        mutableUsers = false;
        groups = {
          media = {
            inherit (config.users.groups.media) gid;
            members = [ "roon-server" ];
          };
          roon-server = { inherit gid; };
        };
        users.roon-server = { inherit uid; };
      };
    };
in
{
  imports = [ inputs.microvm.nixosModules.host ];

  microvm.vms.roon.config = guest;

  # jung only carries the VLAN for the VM, whose traffic skips these chains.
  # Anything jung sent there itself would carry eno1's MAC, and UniFi would think
  # jung had left the main network.
  networking.firewall = {
    extraCommands = ''
      ip46tables -I nixos-fw -i iot -j DROP
      ip46tables -I OUTPUT -o iot -j DROP
    '';
    # The firewall only cleans up its own chains.
    extraStopCommands = "ip46tables -D OUTPUT -o iot -j DROP 2>/dev/null || true";
  };

  systemd = {
    network = {
      netdevs."10-iot" = {
        netdevConfig = {
          Kind = "vlan";
          Name = "iot";
        };
        vlanConfig.Id = 20;
      };
      networks = {
        "20-eth".vlan = [ "iot" ];
        # Has to sort before 20-eth, which matches the MAC this link inherits.
        "10-iot" = {
          matchConfig.Name = "iot";
          linkConfig.RequiredForOnline = "no";
          networkConfig = {
            IPv6AcceptRA = false;
            LinkLocalAddressing = "no";
          };
        };
      };
    };

    services = {
      "microvm-macvtap-interfaces@" = {
        after = [ "sys-subsystem-net-devices-iot.device" ];
        wants = [ "sys-subsystem-net-devices-iot.device" ];
      };
      "microvm-virtiofsd@roon".unitConfig.RequiresMountsFor = [ music ];
    };
  };

  # microvm.nix turns these on for VMs that share memory or a bridge. This one
  # does neither: the first is a side channel, and the second lets any user add
  # interfaces to any bridge.
  hardware.ksm.enable = false;
  security.wrappers.qemu-bridge-helper.enable = false;
}
