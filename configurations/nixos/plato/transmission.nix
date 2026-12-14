# Transmission talks to strangers on the internet all day, so it gets a VM to
# itself. All it can reach is the internet and plato's DNS: not plato's other
# services, and not the tailnet.
#
# It still uses plato's addresses, which forward the peer port to it. Trackers
# and peers don't see a difference.
#
# There's no way to log into it. Its journal goes to microvm@transmission's.
{
  config,
  flake,
  lib,
  ...
}:
let
  inherit (flake) inputs self;
  inherit (config.networking) hostName;

  domain = "transmission.${hostName}.meurer.org";
  state = "/nix/state/var/lib/transmission";

  # The link between plato and the VM.
  link = "vm-torrent";
  host4 = "10.70.0.1";
  guest4 = "10.70.0.2";
  host6 = "fd70:706c:6174:6f::1";
  guest6 = "fd70:706c:6174:6f::2";

  # Transmission stops everything while it moves a finished download. Inside of
  # one share plato can clone it, but between two the VM has to copy it.
  incomplete = "/mnt/emp-next/.incomplete";

  peerPort = 51413;
  rpcPort = 9091;

  guest =
    { modulesPath, pkgs, ... }:
    let
      mac = "52:74:6f:72:00:01";
    in
    {
      imports = [
        "${modulesPath}/profiles/headless.nix"
        self.nixosModules.hardware-fast-networking
      ];

      microvm = {
        hypervisor = "cloud-hypervisor";
        vcpu = 4;
        mem = 4096;
        machineId = "18bdb728-ce01-4c97-a1aa-a3143321af20";
        # O_DIRECT on ZFS gives the disk 128K blocks, which Linux refuses:
        # https://github.com/cloud-hypervisor/cloud-hypervisor/issues/9586
        storeDiskDirect = false;
        # Without one, microvm.nix warns. It's not used: see the service on plato.
        vsock.cid = 3;
        interfaces = [
          {
            type = "tap";
            id = link;
            inherit mac;
          }
        ];
        shares =
          map
            (
              { source, mountPoint }:
              {
                proto = "virtiofs";
                tag = baseNameOf mountPoint;
                inherit source mountPoint;
              }
            )
            (
              [
                {
                  source = state;
                  mountPoint = "/var/lib/transmission";
                }
              ]
              # The torrents refer to their files by path.
              ++ map (dir: {
                source = dir;
                mountPoint = dir;
              }) dirs
            );
      };

      fileSystems."/mnt/emp-staging" = {
        device = incomplete;
        fsType = "none";
        options = [ "bind" ];
      };

      networking = {
        # Only plato can get to this one. It doesn't forward it.
        firewall.allowedTCPPorts = [ rpcPort ];
        nameservers = [ host4 ];
        nftables.enable = true;
        useDHCP = false;
        useNetworkd = true;
      };

      systemd = {
        network.networks."10-plato" = {
          matchConfig.MACAddress = mac;
          address = [
            "${guest4}/30"
            "${guest6}/126"
          ];
          routes = [
            { Gateway = host4; }
            { Gateway = host6; }
          ];
          networkConfig.IPv6AcceptRA = false;
        };

        services = {
          # Keeps even root out of the kernel. nixpkgs doesn't sign its modules, and
          # this refuses those, so it has to wait until they're loaded.
          disable-kernel-module-loading.script = lib.mkAfter ''
            echo confidentiality > /sys/kernel/security/lockdown
          '';
          transmission.serviceConfig = {
            BindPaths = [
              "/mnt/movies"
              # So it can mark the torrents it has added. The module makes this one
              # read-only.
              "/mnt/emp-watch"
            ];
            BindReadOnlyPaths = lib.mkForce [
              builtins.storeDir
              "/etc"
            ];
            # After a reboot, with nothing cached, it takes longer than the default
            # 90 seconds to load all of the torrents.
            TimeoutStartSec = 15 * 60;
          };
        };
      };

      services = {
        journald.settings.Journal = {
          ForwardToConsole = true;
          MaxLevelConsole = "info";
          TTYPath = "/dev/ttyS0";
        };
        resolved.enable = false;
        transmission = {
          enable = true;
          package = pkgs.transmission_4;
          downloadDirPermissions = "774";
          openPeerPorts = true;
          performanceNetParameters = true;
          settings = {
            download-dir = "/mnt/emp-next";
            incomplete-dir = "/mnt/emp-staging";
            incomplete-dir-enabled = true;
            watch-dir = "/mnt/emp-watch";
            watch-dir-enabled = true;
            # inotify doesn't see what plato does to a shared directory, so this
            # looks at every file in it every five seconds.
            watch-dir-force-generic = true;
            peer-port = peerPort;
            # There's no router to ask, or a LAN to find peers on.
            port-forwarding-enabled = false;
            lpd-enabled = false;
            rpc-bind-address = "0.0.0.0";
            rpc-port = rpcPort;
            umask = 2;
            rpc-whitelist = host4;
            rpc-host-whitelist = domain;
            download_queue_size = 15;
            queue_stalled_minutes = 5;
            ratio_limit = 3.0;
            ratio_limit_enabled = true;
          };
        };
      };

      # nixpkgs doesn't have a hardened kernel anymore, so this turns on what the
      # normal one can do.
      boot = {
        kernelParams = [
          "init_on_free=1"
          # Start over instead of carrying on with a broken kernel.
          "oops=panic"
          "page_alloc.shuffle=1"
          "randomize_kstack_offset=on"
          "slab_nomerge"
          "vsyscall=none"
        ];
        kernel.sysctl = {
          "dev.tty.ldisc_autoload" = 0;
          "kernel.dmesg_restrict" = 1;
          "kernel.io_uring_disabled" = 2;
          "kernel.kptr_restrict" = 2;
          "kernel.sysrq" = 0;
          "kernel.unprivileged_bpf_disabled" = 1;
          "kernel.yama.ptrace_scope" = 3;
          "net.core.bpf_jit_harden" = 2;
        };
      };
      security = {
        lockKernelModules = true;
        protectKernelImage = true;
      };
      system = { inherit (config.system) stateVersion; };
      time = { inherit (config.time) timeZone; };

      users = {
        allowNoPasswordLogin = true;
        mutableUsers = false;
      };
    };

  dirs = [
    "/mnt/emp-next"
    "/mnt/emp-watch"
    "/mnt/movies"
  ];
in
{
  imports = [ inputs.microvm.nixosModules.host ];

  microvm.vms.transmission.config = guest;

  networking = {
    firewall.interfaces.${link} = {
      allowedTCPPorts = [ 53 ];
      allowedUDPPorts = [ 53 ];
    };

    nat = {
      enable = true;
      enableIPv6 = true;
      externalInterface = lib.mkDefault "enp1s0";
      internalInterfaces = [ link ];
      forwardPorts =
        lib.mapCartesianProduct
          (
            { proto, destination }:
            {
              inherit proto destination;
              sourcePort = peerPort;
            }
          )
          {
            proto = [
              "tcp"
              "udp"
            ];
            destination = [
              "${guest4}:${toString peerPort}"
              "[${guest6}]:${toString peerPort}"
            ];
          };
    };

    # The firewall's own rules still apply: a packet has to get past both.
    nftables.tables.${link} =
      let
        wan = config.networking.nat.externalInterface;
      in
      {
        family = "inet";
        content = ''
          chain input {
            type filter hook input priority filter - 1; policy accept;
            iifname != "${link}" accept
            ct state { established, related } accept
            icmpv6 type { nd-neighbor-solicit, nd-neighbor-advert } accept
            ip daddr ${host4} meta l4proto { tcp, udp } th dport 53 accept
            drop
          }

          # NAT turns on forwarding for every interface, so this drops whatever
          # it isn't for.
          chain forward {
            type filter hook forward priority filter; policy drop;
            iifname "podman*" oifname != "${link}" accept
            oifname "podman*" iifname != "${link}" accept
            ct state { established, related } accept
            ct state invalid drop
            iifname "${wan}" oifname "${link}" ct status dnat accept
            iifname "${link}" oifname "${wan}" ip saddr ${guest4} ip daddr != {
              0.0.0.0/8, 10.0.0.0/8, 100.64.0.0/10, 127.0.0.0/8, 169.254.0.0/16,
              172.16.0.0/12, 192.168.0.0/16, 224.0.0.0/3
            } accept
            iifname "${link}" oifname "${wan}" ip6 saddr ${guest6} ip6 daddr 2000::/3 accept
          }
        '';
      };
  };

  systemd = {
    network.networks."30-${link}" = {
      matchConfig.Name = link;
      address = [
        "${host4}/30"
        "${host6}/126"
      ];
      linkConfig.RequiredForOnline = "no";
      networkConfig = {
        IPv6AcceptRA = false;
        LLMNR = false;
        MulticastDNS = false;
      };
    };

    services = {
      # The VM's message that it's up can get lost, and then systemd would kill it:
      # https://github.com/microvm-nix/microvm.nix/issues/637
      "microvm@transmission".serviceConfig.Type = lib.mkForce "exec";

      "microvm-virtiofsd@transmission".unitConfig.RequiresMountsFor = [ state ] ++ dirs;

      # With thousands of files, looking at them all keeps Transmission too busy to
      # do anything else. It doesn't look in subdirectories.
      tidy-emp-watch = {
        description = "Put away the torrents that Transmission has added";
        serviceConfig = {
          Type = "oneshot";
          User = "transmission";
        };
        startAt = "daily";
        script = ''
          mkdir -p /mnt/emp-watch/added
          find /mnt/emp-watch -maxdepth 1 -type f -name '*.added' \
            -exec mv -n -t /mnt/emp-watch/added -- {} +
        '';
        unitConfig.RequiresMountsFor = [ "/mnt/emp-watch" ];
      };
    };
    tmpfiles.rules = [
      "d ${incomplete} 0774 transmission transmission"
      # Stash scans emp-next, and shouldn't pick up unfinished downloads.
      "f ${incomplete}/.stashignore 0644 transmission transmission - *"
    ];
  };

  security.acme.certs.${domain} = { };

  services = {
    nginx.virtualHosts.${domain} = {
      useACMEHost = domain;
      forceSSL = true;
      kTLS = true;
      locations."/" = {
        proxyPass = "http://${guest4}:${toString rpcPort}";
        proxyWebsockets = true;
      };
    };
    oauth2-proxy.nginx.virtualHosts.${domain} = { };
  };

  # The files are still this user's, even if it only runs things in the VM.
  users = {
    groups.transmission = {
      gid = config.ids.gids.transmission;
      members = [ "bemeurer" ];
    };
    users.transmission = {
      group = "transmission";
      isSystemUser = true;
      uid = config.ids.uids.transmission;
    };
  };

  # microvm.nix turns these on for VMs that share memory or a bridge. This one
  # does neither: the first is a side channel, and the second lets any user add
  # interfaces to any bridge.
  hardware.ksm.enable = false;
  security.wrappers.qemu-bridge-helper.enable = false;
}
