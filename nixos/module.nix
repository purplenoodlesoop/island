own:
{
  config,
  lib,
  pkgs,
  ...
}:
let
  inherit (lib)
    mkEnableOption
    mkOption
    mkIf
    types
    ;
  cfg = config.services.island;

  machine = types.submodule {
    options = {
      address = mkOption {
        type = types.str;
        description = "The machine's island address.";
      };
      publicKey = mkOption {
        type = types.str;
        description = "The machine's WireGuard public key.";
      };
      name = mkOption {
        type = types.nullOr types.str;
        default = null;
        example = "server";
        description = "The machine's name, lower-case letters, digits and hyphens. The hub's agent certifies SSH keys only for named machines: user certificates name this principal, host certificates this name, `<name>.<domain>` and the address.";
      };
    };
  };

  access = types.submodule {
    options = {
      principal = mkOption {
        type = types.str;
        example = "alice-laptop";
        description = "A principal a certificate must name: a member's roster name as a DNS label, or a machine's name.";
      };
      command = mkOption {
        type = types.nullOr types.str;
        default = null;
        example = "nix-daemon --stdio";
        description = "Forces this command for logins by this principal (`command=` in the principals file).";
      };
      from = mkOption {
        type = types.listOf types.str;
        default = [ ];
        example = [ "10.20.0.1" ];
        description = "Source address patterns this principal may log in from (`from=` in the principals file); empty for any.";
      };
    };
  };

  sshState = "/var/lib/island-ssh";

  principalsFor =
    user: entries:
    pkgs.runCommand "island-principals-${user}" { } ''
      ${cfg.ssh.package}/bin/island ssh principals ${pkgs.writeText "island-access-${user}.json" (builtins.toJSON entries)} > $out
    '';

  service = types.submodule {
    options = {
      address = mkOption {
        type = types.str;
        description = "The island address of the member or machine that serves it: the hub's, the edge's, a machine's or a member's.";
      };
      name = mkOption {
        type = types.str;
        description = "The name the apps show.";
      };
      url = mkOption {
        type = types.str;
        description = "Where a tap opens it.";
      };
      limited = mkOption {
        type = types.listOf types.str;
        default = [ ];
        description = "The limited members, by their names in `limited`, that may reach it and so are told of it; every other limited member is not.";
      };
    };
  };

  lockKey = types.submodule {
    options = {
      name = mkOption {
        type = types.str;
        description = "Whose lock key this is.";
      };
      ed25519 = mkOption {
        type = types.str;
        description = "The Ed25519 half, base64.";
      };
      mlDsa = mkOption {
        type = types.str;
        description = "The ML-DSA-65 half, base64.";
      };
    };
  };

  lockKeys = mkOption {
    type = types.listOf lockKey;
    default = [ ];
    description = "Lock keys trusted before the first signed roster (`island-coordinator locks` on the edge lists those devices offered). With none, lockdown is off and every enrolled device is a member; with any, a device becomes a member only when a roster signed by a trusted lock key admits it.";
  };

  package = mkOption {
    type = types.package;
    default = (own pkgs).island;
    description = "The island package.";
  };

  interface = mkOption {
    type = types.str;
    default = "island";
    description = "The WireGuard interface the island runs on, set up by the host.";
  };

  coordinatorConfig = pkgs.writeText "island-coordinator.json" (
    builtins.toJSON {
      inherit (cfg.coordinator)
        interface
        hub
        edge
        edgeHost
        edgePort
        machines
        prefix
        pool
        dns
        listen
        agentListen
        lockKeys
        ;
      enrolment = {
        inherit (cfg.coordinator.enrolment) host port;
        certificate = if cfg.coordinator.enrolment.tls then "/var/lib/island/enrolment.crt" else null;
        key = if cfg.coordinator.enrolment.tls then "/var/lib/island/enrolment.key" else null;
      };
      database = "/var/lib/island/members.db";
      keys = "/run/island";
      adminSocket = "/run/island/admin.sock";
      hubKeyFile = cfg.coordinator.hubPresharedKeyFile;
      enrolmentKem = "/var/lib/island/enrolment-kem";
      minRosterVersion = cfg.minRosterVersion;
      recoveryKey = cfg.recoveryKey;
      rosterDigest = cfg.rosterDigest;
      inherit (cfg.coordinator) network limited standby;
    }
  );

  agentConfig = pkgs.writeText "island-agent.json" (
    builtins.toJSON {
      inherit (cfg.agent)
        interface
        coordinator
        port
        machines
        hubAddress
        domain
        pool
        edge
        lockKeys
        ;
      keys = "/run/island-agent";
      state = "/var/lib/island-agent";
      names = "/var/lib/island-names/members";
      inherit (cfg.agent)
        rotateEvery
        deliver
        publicAddressSources
        hubPort
        ;
      minRosterVersion = cfg.minRosterVersion;
      recoveryKey = cfg.recoveryKey;
      rosterDigest = cfg.rosterDigest;
      inherit (cfg.agent)
        directoryKey
        prefix
        services
        limited
        name
        ;
      edgeKeyFile = cfg.agent.edgePresharedKeyFile;
      drain =
        if cfg.agent.drain.enable then
          {
            inherit (cfg.agent.drain) url;
            keys = "/var/lib/island-drain";
            members = "/var/lib/island-drain-members/members";
          }
        else
          null;
    }
  );

  drainConfig = pkgs.writeText "island-drain.json" (
    builtins.toJSON {
      host = "127.0.0.1";
      inherit (cfg.agent.drain) port loki;
      keys = "/var/lib/island-drain";
      members = "/var/lib/island-drain-members/members";
    }
  );

  hardening = {
    ProtectSystem = "strict";
    ProtectHome = true;
    PrivateTmp = true;
    PrivateDevices = true;
    NoNewPrivileges = true;
    UMask = "0077";
    ProtectKernelTunables = true;
    ProtectKernelModules = true;
    ProtectKernelLogs = true;
    ProtectControlGroups = true;
    ProtectClock = true;
    ProtectHostname = true;
    ProtectProc = "invisible";
    ProcSubset = "pid";
    RestrictNamespaces = true;
    RestrictRealtime = true;
    RestrictSUIDSGID = true;
    LockPersonality = true;
    MemoryDenyWriteExecute = true;
    SystemCallArchitectures = "native";
    SystemCallFilter = [
      "@system-service"
      "~@resources"
    ];
    TimeoutStopSec = 10;
    RestrictAddressFamilies = [
      "AF_INET"
      "AF_INET6"
      "AF_UNIX"
      "AF_NETLINK"
    ];
  };
in
{
  options.services.island = {
    minRosterVersion = mkOption {
      type = types.ints.unsigned;
      default = 0;
      description = "The lowest roster version the coordinator and the agent accept, so a wiped machine cannot be handed an old roster.";
    };
    rosterDigest = mkOption {
      type = types.nullOr types.str;
      default = null;
      description = "The SHA-256, in hex, of the roster at minRosterVersion; a machine without a roster of its own accepts only that one as its first.";
    };
    recoveryKey = mkOption {
      type = types.nullOr types.str;
      default = null;
      description = "Ignored. The recovery key is whichever one the signed roster trusts, anchored by rosterDigest; kept so existing configurations still evaluate.";
    };
    coordinator = {
      enable = mkEnableOption "the island's coordinator, on the edge";
      inherit package interface;
      hub = mkOption {
        type = machine;
        description = "The hub: its island address and public key.";
      };
      edge = mkOption {
        type = machine;
        description = "This machine: its island address and public key.";
      };
      edgeHost = mkOption {
        type = types.str;
        description = "This machine's public address, where members reach its WireGuard.";
      };
      edgePort = mkOption {
        type = types.port;
        default = 51820;
        description = "This machine's WireGuard port.";
      };
      machines = mkOption {
        type = types.listOf machine;
        default = [ ];
        description = "Members the host declares itself, which the coordinator never adds or removes.";
      };
      prefix = mkOption {
        type = types.int;
        default = 24;
        description = "The island subnet's prefix length.";
      };
      pool = {
        first = mkOption {
          type = types.str;
          description = "The first address given to enrolled members.";
        };
        last = mkOption {
          type = types.str;
          description = "The last address given to enrolled members.";
        };
      };
      dns = mkOption {
        type = types.str;
        description = "The resolver members use while connected.";
      };
      listen = mkOption {
        type = types.port;
        default = 7400;
        description = "Where `Island` is served to the apps, on the edge's island address, over TLS with the enrolment certificate.";
      };
      agentListen = mkOption {
        type = types.port;
        default = 7401;
        description = "Where `Island` is served in plaintext to the hub's agent, on the edge's island address; the host's firewall should open it to the hub alone.";
      };
      inherit lockKeys;
      network = mkOption {
        type = types.nullOr types.str;
        default = null;
        example = "/var/lib/island/network.json";
        description = "A file on the edge holding the network descriptor in the app's deployment.json form. The coordinator serves it to devices that join from an invitation, and `island-coordinator invite` prints the invitation as text and a QR code. It is read when asked for, so it can be put in place or replaced while the coordinator runs; one that does not decode, or names other keys than the edge holds, stops the coordinator at start.";
      };
      limited = mkOption {
        type = types.attrsOf types.str;
        default = { };
        example = {
          guest-laptop = "10.20.0.40";
        };
        description = "Limited members by name, each with its island address. The apps offer each name not yet enrolled when adding a device, and the coordinator gives its address out only to an invitation for that name (or to `island-coordinator invite --address` on the edge), relays its pair keys with the hub alone, never with another member, shows it no neighbours, shows it to no member as a neighbour and lets it invite nobody; the hub's directory shows it no other member or machine and shows it to none, and a machine told of it (`services.island.machine.limited`) never links with it. What they may reach through the hub and on each machine is the hosts' firewalls to decide.";
      };
      standby = mkOption {
        type = types.nullOr (
          types.submodule {
            options = {
              first = mkOption {
                type = types.port;
                description = "The first public UDP port.";
              };
              last = mkOption {
                type = types.port;
                description = "The last public UDP port.";
              };
            };
          }
        );
        default = null;
        example = {
          first = 7500;
          last = 7699;
        };
        description = "Public UDP ports on which members reach each other through this machine while the hub is silent, two for each pair of members; the module opens them in the host's firewall. The edge carries the packets sealed between the two members, with a pre-shared key that it never holds (docs/standby.md). Null: it never stands by.";
      };
      hubPresharedKeyFile = mkOption {
        type = types.nullOr types.str;
        default = null;
        description = "The pre-shared key the host's WireGuard configuration gives the hub's peer. Rotations of the hub's link derive from it; without it the hub's link is not rotated.";
      };
      enrolment = {
        host = mkOption {
          type = types.str;
          default = "0.0.0.0";
          description = "Where `Enrolment` is served.";
        };
        port = mkOption {
          type = types.port;
          default = 7443;
          description = "The enrolment port.";
        };
        tls = mkOption {
          type = types.bool;
          default = true;
          description = "Serve enrolment over TLS with a self-signed certificate made on first start; its SHA-256 fingerprint is written to /var/lib/island/enrolment.sha256 for the app to pin.";
        };
      };
    };

    tunnel = {
      enable = mkEnableOption "the island app's tunnel helper, on a Linux desktop: the app's WireGuard interface, its keys and this device's lock keys, behind /run/island/tunnel.sock for the group island";
      inherit package;
      interface = mkOption {
        type = types.str;
        default = "island";
        description = "The WireGuard interface the helper creates and owns.";
      };
      users = mkOption {
        type = types.listOf types.str;
        default = [ ];
        description = "Users who may run the app's tunnel: they join the group island.";
      };
      forgetAfter = mkOption {
        type = types.ints.positive;
        default = 300;
        description = "Seconds without a word from the app before the tunnel drops its direct neighbours, so a removal cannot be outlived by a stale peer.";
      };
    };

    machine = {
      enable = mkEnableOption "direct links for a machine the host configures itself (one of the network descriptor's machines, with the hub as its only static peer): members pair with it straight over the island, it reports its local addresses to the hub, and every neighbour it has no fresh direct handshake with stays reachable through the hub";
      inherit package interface;
      network = mkOption {
        type = types.str;
        example = "/var/lib/island-machine/network.json";
        description = "A file on this machine holding the island's network descriptor, in the app's deployment.json form or as `island join --invite` saves it. Its machines must list this machine's WireGuard key; the hub's directory key and the lock keys come from it.";
      };
      port = mkOption {
        type = types.port;
        default = 740;
        description = "The network descriptor's deliverPort, where members pair with this machine on its island address; the module opens it on the interface.";
      };
      keep = mkOption {
        type = types.listOf types.str;
        default = map (peer: peer.publicKey) (
          config.networking.wireguard.interfaces.${cfg.machine.interface}.peers or [ ]
        );
        defaultText = lib.literalExpression "the public keys of networking.wireguard.interfaces.<interface>.peers";
        description = "Peers the host configures on the interface, which the service never touches. Every other peer on the interface is a neighbour it added, and it removes those when it starts and stops.";
      };
      limited = mkOption {
        type = types.listOf types.str;
        default = [ ];
        example = [ "10.20.0.18" ];
        description = "The island addresses of the limited members (`services.island.coordinator.limited`). A limited member pairs only with the hub: the machine never takes one as a neighbour, so never sends it anything straight, and refuses its pair offers; it reaches the machine through the hub alone.";
      };
    };

    ssh = {
      enable = mkEnableOption "SSH by island identity: this machine's sshd trusts only the island's certificate authority on the hub, and `island ssh` keeps its host certificate, the revocation list and the chosen users' certificates current";
      inherit package;
      hub = mkOption {
        type = types.str;
        example = "10.20.0.1";
        description = "The hub's island address, where its agent certifies keys.";
      };
      port = mkOption {
        type = types.port;
        default = 740;
        description = "The hub's port for `Hub`.";
      };
      hostKey = mkOption {
        type = types.str;
        default = "/etc/ssh/ssh_host_ed25519_key";
        description = "The ed25519 host key whose public half the hub certifies, when sshd runs here.";
      };
      users = mkOption {
        type = types.listOf types.str;
        default = [ ];
        example = [ "root" ];
        description = "Local users given a key and a user certificate as this machine, whose principal is this machine's name, so services such as nix-daemon's remote builds or a backup puller SSH by certificate. Their ssh reads the key, the certificate, the island's `@cert-authority` line and the revocation list from ${sshState} for island hosts alone.";
      };
      access = mkOption {
        type = types.attrsOf (types.listOf access);
        default = { };
        example = {
          alice = [ { principal = "alice-laptop"; } ];
          builder = [
            {
              principal = "gateway";
              command = "nix-daemon --stdio";
            }
          ];
        };
        description = "For each local user, the principals that may log in as it, each with an optional forced command and source patterns. A user not listed accepts no certificate, and no user accepts a key without one: sshd reads no authorized_keys.";
      };
    };

    agent = {
      enable = mkEnableOption "the island's agent, on the hub";
      inherit package interface;
      coordinator = mkOption {
        type = types.str;
        description = "The edge's island address.";
      };
      port = mkOption {
        type = types.port;
        default = 7401;
        description = "The coordinator's plaintext port for the agent.";
      };
      edge = mkOption {
        type = machine;
        description = "The edge: its island address and public key.";
      };
      pool = {
        first = mkOption {
          type = types.str;
          description = "The first address the coordinator gives members.";
        };
        last = mkOption {
          type = types.str;
          description = "The last address the coordinator gives members.";
        };
      };
      inherit lockKeys;
      hubAddress = mkOption {
        type = types.str;
        description = "This machine's island address.";
      };
      domain = mkOption {
        type = types.str;
        default = "island";
        description = "The suffix of members' names; the agent writes `<address> <name>.<domain>` lines to /var/lib/island-names/members for a resolver's hostsdir.";
      };
      machines = mkOption {
        type = types.listOf machine;
        default = [ ];
        description = "Peers the host declares itself, which the agent never removes.";
      };
      prefix = mkOption {
        type = types.ints.between 8 30;
        default = 24;
        description = "The island subnet's prefix length; members' local addresses inside it are never signed into the directory.";
      };
      name = mkOption {
        type = types.nullOr types.str;
        default = null;
        example = "gateway";
        description = "The hub's name, which the agent signs into the directory and the apps show on its row; without one they show Home.";
      };
      services = mkOption {
        type = types.listOf service;
        default = [ ];
        example = [
          {
            address = "10.20.0.2";
            name = "notes";
            url = "https://notes.island.example";
          }
          {
            address = "10.20.0.2";
            name = "wiki";
            url = "https://wiki.island.example";
            limited = [ "guest-laptop" ];
          }
        ];
        description = "Services on the island, in the order the apps list them. The agent signs them into the directory it serves members itself, never the one the edge relays, and the apps show each under the row of the member or machine at its address; a tap opens its URL and a long press copies it.";
      };
      limited = mkOption {
        type = types.attrsOf types.str;
        default = { };
        example = {
          guest-laptop = "10.20.0.40";
        };
        description = "The limited members the coordinator declares (`services.island.coordinator.limited`), by name with each one's island address. A limited member is told only of the services that name it, and the directory the agent serves shows it no other member or machine and shows it to no one, since it pairs only with the hub.";
      };
      directoryKey = mkOption {
        type = types.nullOr types.str;
        default = null;
        description = "Set when the apps pin the hub's directory key: the agent then refuses to make a new one if it is missing.";
      };
      publicAddressSources = mkOption {
        type = types.listOf types.str;
        default = [
          "https://api.ipify.org"
          "https://ipv4.icanhazip.com"
        ];
        description = "HTTPS services asked for the hub's public IPv4 address; the hub signs it into the directory only when all of them agree.";
      };
      hubPort = mkOption {
        type = types.port;
        default = 51820;
        description = "The UDP port the home router forwards to the hub.";
      };
      deliver = mkOption {
        type = types.port;
        default = 740;
        description = "Where the agent takes signed rosters straight from members, on the hub's island address, so the edge cannot hold one back.";
      };
      rotateEvery = mkOption {
        type = types.ints.positive;
        default = 120;
        description = "Seconds between rotations of the link to the edge, each a fresh ML-KEM-768 exchange.";
      };
      edgePresharedKeyFile = mkOption {
        type = types.nullOr types.str;
        default = null;
        description = "The pre-shared key the host's WireGuard configuration gives the edge's peer. Rotations of the link to the edge derive from it, and the agent falls back to it when the link goes silent; without it the link is not rotated.";
      };
      drain = {
        enable = mkEnableOption "the log drain beside the agent, which takes members' sealed logs and hands them to Loki";
        url = mkOption {
          type = types.str;
          example = "https://logs.island.example";
          description = "Where members send their logs, as they reach the drain whether or not their tunnel is up; the agent signs it into the directory it serves them, with the drain's keys.";
        };
        port = mkOption {
          type = types.port;
          default = 7470;
          description = "The drain's port on 127.0.0.1, which the host's proxy or tunnel serves at `url`.";
        };
        loki = mkOption {
          type = types.str;
          example = "http://127.0.0.1:3500/loki/api/v1/push";
          description = "The Loki push endpoint the drain hands each opened batch to, its lines labelled with the member's name.";
        };
      };
    };
  };

  config = lib.mkMerge [
    (mkIf cfg.coordinator.enable {
      systemd.services.island-coordinator = {
        description = "The island's coordinator";
        wantedBy = [ "multi-user.target" ];
        after = [ "wireguard-${cfg.coordinator.interface}.service" ];
        wants = [ "wireguard-${cfg.coordinator.interface}.service" ];
        serviceConfig = hardening // {
          ExecStart = "${cfg.coordinator.package}/bin/island-coordinator run ${coordinatorConfig}";
          StateDirectory = "island";
          StateDirectoryMode = "0700";
          RuntimeDirectory = "island";
          RuntimeDirectoryMode = "0700";
          AmbientCapabilities = [ "CAP_NET_ADMIN" ];
          CapabilityBoundingSet = [ "CAP_NET_ADMIN" ];
          Restart = "always";
          RestartSec = 5;
        };
      };
      environment.systemPackages = [ cfg.coordinator.package ];
      networking.firewall.allowedUDPPortRanges = lib.mkIf (cfg.coordinator.standby != null) [
        {
          from = cfg.coordinator.standby.first;
          to = cfg.coordinator.standby.last;
        }
      ];
    })

    (mkIf cfg.tunnel.enable {
      users.groups.island.members = cfg.tunnel.users;
      security.polkit.enable = true;
      networking.dhcpcd.denyInterfaces = [ cfg.tunnel.interface ];
      networking.networkmanager.unmanaged = [ "interface-name:${cfg.tunnel.interface}" ];
      environment.systemPackages = [
        cfg.tunnel.package
        (pkgs.runCommand "island-sign-policy" { } ''
          mkdir -p "$out/share/polkit-1/actions"
          ${cfg.tunnel.package}/bin/island tunneld policy > "$out/share/polkit-1/actions/dev.island.sign.policy"
        '')
      ];
      systemd.services.island-tunnel = {
        description = "The island app's tunnel helper";
        wantedBy = [ "multi-user.target" ];
        wants = [ "network-online.target" ];
        after = [ "network-online.target" ];
        path = [
          config.security.polkit.package.bin
          config.systemd.package
        ];
        serviceConfig =
          removeAttrs hardening [
            "ProtectProc"
            "ProcSubset"
          ]
          // {
            ExecStart = "${cfg.tunnel.package}/bin/island tunneld run --interface ${cfg.tunnel.interface} --group island --forget-after ${toString cfg.tunnel.forgetAfter}";
            Group = "island";
            StateDirectory = "island-tunnel";
            StateDirectoryMode = "0700";
            RuntimeDirectory = "island";
            RuntimeDirectoryMode = "0750";
            AmbientCapabilities = [ "CAP_NET_ADMIN" ];
            CapabilityBoundingSet = [ "CAP_NET_ADMIN" ];
            Restart = "always";
            RestartSec = 5;
          };
      };
    })

    (mkIf cfg.machine.enable {
      systemd.services.island-machine = {
        description = "Direct links between this machine and the island's members";
        wantedBy = [ "multi-user.target" ];
        after = [ "wireguard-${cfg.machine.interface}.service" ];
        wants = [ "wireguard-${cfg.machine.interface}.service" ];
        serviceConfig = hardening // {
          ExecStart = lib.concatStringsSep " " (
            [
              "${cfg.machine.package}/bin/island machine"
              "--network ${cfg.machine.network}"
              "--interface ${cfg.machine.interface}"
            ]
            ++ map (key: "--keep ${key}") cfg.machine.keep
            ++ map (address: "--limited ${address}") cfg.machine.limited
          );
          MemoryMax = "256M";
          AmbientCapabilities = [
            "CAP_NET_ADMIN"
            "CAP_NET_BIND_SERVICE"
          ];
          CapabilityBoundingSet = [
            "CAP_NET_ADMIN"
            "CAP_NET_BIND_SERVICE"
          ];
          Restart = "always";
          RestartSec = 5;
        };
      };
      networking.firewall.interfaces.${cfg.machine.interface}.allowedTCPPorts = [ cfg.machine.port ];
    })

    (mkIf cfg.ssh.enable {
      systemd.services.island-ssh = {
        description = "SSH certificates for this machine from the island's authority";
        wantedBy = [ "multi-user.target" ];
        wants = [ "network-online.target" ];
        after = [ "network-online.target" ];
        path = [ config.programs.ssh.package ];
        serviceConfig = hardening // {
          ExecStart = lib.concatStringsSep " " (
            [
              "${cfg.ssh.package}/bin/island ssh run"
              "--hub ${cfg.ssh.hub}"
              "--port ${toString cfg.ssh.port}"
              "--state ${sshState}"
            ]
            ++ lib.optional config.services.openssh.enable "--host-key ${cfg.ssh.hostKey}"
            ++ map (user: "--user ${user}") cfg.ssh.users
          );
          StateDirectory = "island-ssh";
          StateDirectoryMode = "0755";
          MemoryMax = "128M";
          AmbientCapabilities = [
            "CAP_CHOWN"
            "CAP_NET_BIND_SERVICE"
          ];
          CapabilityBoundingSet = [
            "CAP_CHOWN"
            "CAP_NET_BIND_SERVICE"
          ];
          Restart = "always";
          RestartSec = 5;
        };
      };

      programs.ssh.extraConfig = ''
        Include ${sshState}/ssh_config
      '';

      environment.etc = lib.mapAttrs' (
        user: entries:
        lib.nameValuePair "ssh/island-principals/${user}" {
          mode = "0444";
          source = principalsFor user entries;
        }
      ) cfg.ssh.access;

      services.openssh = mkIf config.services.openssh.enable {
        authorizedKeysFiles = lib.mkForce [ "none" ];
        settings = {
          TrustedUserCAKeys = "${sshState}/authority.pub";
          HostCertificate = "${sshState}/host-cert.pub";
          AuthorizedPrincipalsFile = "/etc/ssh/island-principals/%u";
          RevokedKeys = "${sshState}/revoked.krl";
        };
      };

      systemd.services.island-ssh-revocations = mkIf config.services.openssh.enable {
        description = "An empty SSH revocation list until the hub's arrives";
        wantedBy = [
          "multi-user.target"
          "sshd.service"
          "sshd.socket"
        ];
        before = [
          "sshd.service"
          "sshd.socket"
          "island-ssh.service"
        ];
        unitConfig.ConditionPathExists = "!${sshState}/revoked.krl";
        path = [
          config.programs.ssh.package
          pkgs.coreutils
        ];
        serviceConfig.Type = "oneshot";
        script = ''
          install -d -m 0755 ${sshState}
          ssh-keygen -q -k -f ${sshState}/revoked.krl.empty /dev/null
          mv -n ${sshState}/revoked.krl.empty ${sshState}/revoked.krl
          rm -f ${sshState}/revoked.krl.empty
        '';
      };

      systemd.paths.island-ssh-host-certificate = mkIf config.services.openssh.enable {
        wantedBy = [ "multi-user.target" ];
        pathConfig.PathChanged = "${sshState}/host-cert.pub";
      };

      systemd.services.island-ssh-host-certificate = mkIf config.services.openssh.enable {
        description = "Reload sshd with its renewed host certificate";
        serviceConfig = {
          Type = "oneshot";
          ExecStart = "${config.systemd.package}/bin/systemctl try-reload-or-restart sshd.service";
        };
      };
    })

    (mkIf cfg.agent.enable {
      systemd.services.island-agent = {
        description = "Keep the hub's island peers equal to the members";
        wantedBy = [ "multi-user.target" ];
        path = [ config.programs.ssh.package ];
        # The drain's keys are there once its unit has started, and the agent reads them when it starts.
        after = [
          "wireguard-${cfg.agent.interface}.service"
        ]
        ++ lib.optional cfg.agent.drain.enable "island-drain.service";
        wants = [
          "wireguard-${cfg.agent.interface}.service"
        ]
        ++ lib.optional cfg.agent.drain.enable "island-drain.service";
        serviceConfig = hardening // {
          ExecStart = "${cfg.agent.package}/bin/island-agent run ${agentConfig}";
          RuntimeDirectory = "island-agent";
          RuntimeDirectoryMode = "0700";
          RuntimeDirectoryPreserve = "yes";
          MemoryMax = "512M";
          StateDirectory = "island-agent island-names island-drain-members";
          StateDirectoryMode = "0700";
          ExecStartPost = "${pkgs.coreutils}/bin/chmod 0755 /var/lib/island-names /var/lib/island-drain-members";
          AmbientCapabilities = [
            "CAP_NET_ADMIN"
            "CAP_NET_BIND_SERVICE"
          ];
          CapabilityBoundingSet = [
            "CAP_NET_ADMIN"
            "CAP_NET_BIND_SERVICE"
          ];
          Restart = "always";
          RestartSec = 5;
        };
      };
    })

    (mkIf (cfg.agent.enable && cfg.agent.drain.enable) {
      systemd.services.island-drain = {
        description = "Take the island members' sealed logs and hand them to Loki";
        wantedBy = [ "multi-user.target" ];
        after = [ "network.target" ];
        serviceConfig = hardening // {
          ExecStartPre = "${cfg.agent.package}/bin/island-agent drain-keys ${drainConfig}";
          ExecStart = "${cfg.agent.package}/bin/island-agent drain ${drainConfig}";
          DynamicUser = true;
          StateDirectory = "island-drain";
          StateDirectoryMode = "0711";
          RestrictAddressFamilies = [
            "AF_INET"
            "AF_INET6"
          ];
          Restart = "always";
          RestartSec = 5;
        };
      };
    })
  ];
}
