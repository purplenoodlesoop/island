{
  clock,
  lib,
  module,
  pkgs,
  runTest,
  programs,
  protocol,
  ...
}:
let
  fixtures = import ./test-fixtures.nix { inherit pkgs; };
  inherit (fixtures)
    hubKey
    edgeKey
    linkKey
    lockFiles
    secondLockFiles
    twoLockKeys
    trustFileWith
    bring
    hubPrivate
    edgePrivate
    ;

  machinePrivate = "MMU7SGVy+qsSkTrbajNp32ZqtcF3c1vUG06k4Fik038=";
  machineKey = "VP+pg0wkMLZpMtY6QedzJET/2I6+hc6sNZMDgIdd1jI=";
  trustFile = trustFileWith twoLockKeys;

  machineLink = toString (
    pkgs.writeText "island-machine-psk" "CwiFBZYYBrpEkbg+y57uF2+NAnEz9j2qPQRpnNs4+7k="
  );

  common = island: {
    imports = [ module ];
    networking.firewall.enable = false;
    networking.useDHCP = false;
    environment.systemPackages = [
      pkgs.wireguard-tools
      pkgs.jq
      pkgs.iptables
      island
    ];
  };

  placed = interface: address: gateway: {
    networking.interfaces.${interface} = {
      ipv4.addresses = lib.mkForce [
        {
          inherit address;
          prefixLength = 24;
        }
      ];
      ipv6.addresses = lib.mkForce [ ];
    };
    networking.defaultGateway = lib.mkIf (gateway != null) {
      address = gateway;
      inherit interface;
    };
  };

  wan = vlans: {
    virtualisation.vlans = vlans;
  };

  lanMember = address: {
    imports = [
      (common programs.member)
      (wan [ 2 ])
      (placed "eth1" address "192.168.7.1")
    ];
  };

  nodes = {
    edge = {
      imports = [
        (common programs.edge)
        (wan [ 1 ])
        (placed "eth1" "203.0.113.3" null)
      ];
      environment.systemPackages = [ pkgs.sqlite ];
      networking.wireguard.interfaces.island = {
        ips = [ "10.20.0.3/24" ];
        listenPort = 51820;
        privateKeyFile = toString (pkgs.writeText "island-key" edgePrivate);
        peers = [
          {
            publicKey = hubKey;
            presharedKeyFile = linkKey;
            allowedIPs = [ "10.20.0.1/32" ];
          }
        ];
      };
      services.island.coordinator = {
        enable = true;
        package = programs.edge;
        hub = {
          address = "10.20.0.1";
          publicKey = hubKey;
        };
        edge = {
          address = "10.20.0.3";
          publicKey = edgeKey;
        };
        edgeHost = "203.0.113.3";
        machines = [
          {
            address = "10.20.0.2";
            publicKey = machineKey;
          }
        ];
        pool = {
          first = "10.20.0.10";
          last = "10.20.0.20";
        };
        dns = "10.20.0.1";
        hubPresharedKeyFile = linkKey;
        network = "/var/lib/island/network.json";
        lockKeys = twoLockKeys;
      };
    };

    hub = {
      imports = [
        (common programs.hub)
        (wan [
          1
          2
        ])
        (placed "eth1" "203.0.113.1" null)
      ];
      networking.interfaces.eth2 = {
        ipv4.addresses = lib.mkForce [
          {
            address = "192.168.7.5";
            prefixLength = 24;
          }
        ];
        ipv6.addresses = lib.mkForce [ ];
      };
      networking.wireguard.interfaces.island = {
        ips = [ "10.20.0.1/24" ];
        listenPort = 51820;
        privateKeyFile = toString (pkgs.writeText "island-key" hubPrivate);
        peers = [
          {
            publicKey = edgeKey;
            presharedKeyFile = linkKey;
            allowedIPs = [ "10.20.0.3/32" ];
            endpoint = "203.0.113.3:51820";
            persistentKeepalive = 1;
          }
          {
            publicKey = machineKey;
            presharedKeyFile = machineLink;
            allowedIPs = [ "10.20.0.2/32" ];
          }
        ];
      };
      boot.kernel.sysctl."net.ipv4.ip_forward" = 1;
      services.island.agent = {
        enable = true;
        package = programs.hub;
        coordinator = "10.20.0.3";
        hubAddress = "10.20.0.1";
        rotateEvery = 10;
        publicAddressSources = [ "file:///run/island-test/address" ];
        edgePresharedKeyFile = linkKey;
        lockKeys = twoLockKeys;
        edge = {
          address = "10.20.0.3";
          publicKey = edgeKey;
        };
        pool = {
          first = "10.20.0.10";
          last = "10.20.0.20";
        };
        machines = [
          {
            address = "10.20.0.3";
            publicKey = edgeKey;
          }
          {
            address = "10.20.0.2";
            publicKey = machineKey;
          }
        ];
      };
    };

    router = {
      imports = [
        (common programs.member)
        (wan [
          1
          2
        ])
        (placed "eth1" "203.0.113.9" null)
      ];
      networking.interfaces.eth2 = {
        ipv4.addresses = lib.mkForce [
          {
            address = "192.168.7.1";
            prefixLength = 24;
          }
        ];
        ipv6.addresses = lib.mkForce [ ];
      };
      networking.nat = {
        enable = true;
        externalInterface = "eth1";
        internalInterfaces = [ "eth2" ];
      };
    };

    server = {
      imports = [
        (lanMember "192.168.7.20")
      ];
      networking.wireguard.interfaces.island = {
        ips = [ "10.20.0.2/24" ];
        privateKeyFile = toString (pkgs.writeText "island-key" machinePrivate);
        peers = [
          {
            publicKey = hubKey;
            presharedKeyFile = machineLink;
            allowedIPs = [ "10.20.0.0/24" ];
            endpoint = "203.0.113.1:51820";
            persistentKeepalive = 5;
          }
        ];
      };
      services.island.machine = {
        enable = true;
        package = programs.member;
        network = "/var/lib/island-machine/network.json";
      };
    };

    alpha = lanMember "192.168.7.21";
    beta = lanMember "192.168.7.22";
  };

  farRouter = {
    imports = [
      (common programs.member)
      (wan [
        1
        3
      ])
      (placed "eth1" "203.0.113.10" null)
    ];
    networking.interfaces.eth2 = {
      ipv4.addresses = lib.mkForce [
        {
          address = "192.168.8.1";
          prefixLength = 24;
        }
      ];
      ipv6.addresses = lib.mkForce [ ];
    };
    networking.nat = {
      enable = true;
      externalInterface = "eth1";
      internalInterfaces = [ "eth2" ];
    };
    networking.firewall.enable = lib.mkForce true;
  };

  farMember = {
    imports = [
      (common programs.member)
      (wan [ 3 ])
      (placed "eth1" "192.168.8.30" "192.168.8.1")
    ];
  };

  fast = import ./fast-clock.nix { inherit lib pkgs; };

  setup = ''
    ${fast clock}
    import json
    import shlex

    start_all()
    router.wait_until_succeeds("iptables -t nat -S | grep -q MASQUERADE", timeout=120)
    router.succeed("${pkgs.conntrack-tools}/bin/conntrack -F")
    edge.wait_for_unit("island-coordinator.service")
    hub.wait_for_unit("island-agent.service")
    hub.succeed("mkdir -p /run/island-test && echo 203.0.113.1 > /run/island-test/address")
    hub.succeed("cp -r ${lockFiles} /root/lock && cp -r ${secondLockFiles} /root/second && chmod -R u+w /root/lock /root/second")
    edge.wait_until_succeeds("journalctl -u island-coordinator | grep -q 'the hub moved'", timeout=60)
    kem = edge.succeed("base64 -w0 /var/lib/island/enrolment-kem/kem.pub").strip()
    hub.wait_for_file("/var/lib/island-agent/signing/ml-dsa.pub")
    signing = {part: hub.succeed(f"base64 -w0 /var/lib/island-agent/signing/{part}.pub").strip() for part in ["ed25519", "ml-dsa"]}
    edge.wait_for_file("/var/lib/island/enrolment.crt")
    network = {
        "host": "203.0.113.3",
        "port": 7443,
        "certificate": edge.succeed("cat /var/lib/island/enrolment.crt"),
        "hubKey": "${hubKey}",
        "hubAddress": "10.20.0.1",
        "edgeKey": "${edgeKey}",
        "edgeAddress": "10.20.0.3",
        "edgeName": "edge",
        "edgePort": 51820,
        "prefix": 24,
        "coordinatorPort": 7400,
        "edgeKem": kem,
        "hubSigning": {"ed25519": signing["ed25519"], "mlDsa": signing["ml-dsa"]},
        "poolFirst": "10.20.0.10",
        "poolLast": "10.20.0.20",
        "machines": [{"name": "server", "address": "10.20.0.2", "publicKey": "${machineKey}"}],
        "lockKeys": json.loads('${builtins.toJSON twoLockKeys}'),
    }
    started = shlex.quote(json.dumps(dict(network, machines=[])))
    described = shlex.quote(json.dumps(network))
    edge.succeed(f"echo {started} > /var/lib/island/network.json")
    hub.succeed(f"echo {started} > /root/started.json && echo {described} > /root/with-server.json")
    server.succeed(f"mkdir -p /var/lib/island-machine && echo {described} > /var/lib/island-machine/network.json")
    server.succeed("systemctl restart island-machine")
    server.wait_for_unit("island-machine.service")

    names = ""

    def follow(machine):
        machine.succeed(f"systemd-run --unit island-follow --setenv=PATH=/run/current-system/sw/bin island follow --network /root/network --interface island --rotate-every 10 {names} --edge-base $(jq -r .edge.presharedKey /root/membership.json)")

    def start_again(machine, observer, *keys):
        machine.succeed("systemctl stop island-follow && (systemctl reset-failed island-follow || true)")
        for key in keys:
            machine.succeed(f"wg set island peer '{key}' remove")
        since = observer.succeed("date +%s").strip()
        follow(machine)
        return since

    def enrol(machine, name):
        invite = edge.succeed("island-coordinator invite | awk '/^invite/ {print $2}'").strip()
        machine.succeed("wg genkey > /root/key && chmod 600 /root/key")
        machine.succeed(f"island join '{invite}' --name {name} --public-key \"$(wg pubkey < /root/key)\" --network /root/network > /root/membership.json")
        machine.succeed("${bring} /root/membership.json /root/key")
        follow(machine)
        key = machine.succeed("wg pubkey < /root/key").strip()
        address = machine.succeed("jq -r .address /root/membership.json").strip()
        hub.succeed(f"echo yes | island roster --trust ${trustFile} --lock /root/lock approve --public-key '{key}' --name {name} --address {address}")
        return key, address

    def direct(machine, key, address, lan, within=180):
        machine.wait_until_succeeds(f"wg show island allowed-ips | grep -F '{key}' | grep -q '{address}/32'", timeout=within)
        machine.succeed(f"wg show island endpoints | grep -F '{key}' | grep -q '{lan}:'")

    def through_home(machine, key, address):
        machine.wait_until_succeeds(f"! wg show island allowed-ips | grep -F '{key}' | grep -q '{address}/32'", timeout=300)
  '';

  enrolled = members: ''
    with subtest("the hub sees every LAN device at the router's address, which leads nowhere"):
        server.wait_until_succeeds("ping -c1 -W1 10.20.0.1", timeout=60)
        members = [${lib.concatStringsSep ", " members}]
        for machine in members:
            machine.succeed("ip link add bridge0 type dummy && ip addr add 172.17.0.1/16 dev bridge0 && ip link set bridge0 up")
        joined = {machine.name: enrol(machine, machine.name) for machine in members}
        for machine in members:
            machine.wait_until_succeeds("ping -c1 -W1 10.20.0.1", timeout=150)
        for key, _ in joined.values():
            hub.wait_until_succeeds(f"wg show island endpoints | grep -F '{key}' | grep -q '203.0.113.9:'", timeout=60)
    ${lib.concatMapStringsSep "\n" (
      member: ''${member}_key, ${member}_address = joined["${member}"]''
    ) members}
  '';

  linked = ''
    with subtest("two members on one LAN link directly through their local candidates"):
        direct(alpha, beta_key, beta_address, "192.168.7.22")
        direct(beta, alpha_key, alpha_address, "192.168.7.21")
        alpha.succeed(f"ping -c3 -W2 {beta_address}")
        tried = [machine.execute("journalctl -u island-follow | grep -q 'trying .* at 192.168.7.2[12]:'")[0] for machine in [alpha, beta]]
        assert 0 in tried, tried
        for machine in [alpha, beta]:
            machine.fail("journalctl -u island-follow | grep -q 'trying .* at 172.17.0.1:'")
  '';

  hairpin = ''
    with subtest("home seeing a member at its router's own address is no move, and its neighbours stay direct"):
        snat = "POSTROUTING -s 192.168.7.21 -d 203.0.113.1 -p udp -j SNAT --to-source 192.168.7.1"
        flush = "${pkgs.conntrack-tools}/bin/conntrack -F"
        hub.succeed("ip route replace 192.168.7.0/24 via 203.0.113.9")
        since = beta.succeed("date +%s").strip()
        for _ in range(2):
            router.succeed(f"iptables -t nat -I {snat} && {flush}")
            hub.wait_until_succeeds(f"wg show island endpoints | grep -F '{alpha_key}' | grep -q '192.168.7.1:'", timeout=60)
            beta.sleep(12)
            router.succeed(f"iptables -t nat -D {snat} && {flush}")
            hub.wait_until_succeeds(f"wg show island endpoints | grep -F '{alpha_key}' | grep -q '203.0.113.9:'", timeout=60)
            beta.sleep(12)
        beta.fail(f"journalctl -u island-follow --since @{since} | grep -qF 'the hub lists {alpha_key}'")
        beta.succeed(f"wg show island allowed-ips | grep -F '{alpha_key}' | grep -q '{alpha_address}/32'")
        alpha.succeed(f"wg show island allowed-ips | grep -F '{beta_key}' | grep -q '{beta_address}/32'")
        alpha.succeed(f"ping -c3 -W2 {beta_address}")
  '';

  startedAgain = ''
    with subtest("a member that starts again without its pairs makes its neighbour drop the direct link at once"):
        since = start_again(alpha, beta, beta_key)
        # The member logs this only after it cleared alpha's direct route. Sampling allowed-ips afterwards would race the
        # pairing that follows, which can take alpha direct again within half a second.
        beta.wait_until_succeeds(f"journalctl -u island-follow --since @{since} | grep -qF 'the hub lists {alpha_key} as started again: through the hub until it answers'", timeout=30)
        alpha.wait_until_succeeds(f"ping -c1 -W1 {beta_address}", timeout=20)
        # They may take each other direct in this very moment, one a little before the other, which can cost a packet.
        beta.succeed(f"ping -c3 -W2 {alpha_address}")
        direct(alpha, beta_key, beta_address, "192.168.7.22", within=120)
        direct(beta, alpha_key, alpha_address, "192.168.7.21", within=60)
        alpha.succeed(f"ping -c3 -W2 {beta_address}")
  '';

  machineStartedAgain = ''
    with subtest("a member that starts again without its pairs makes a machine drop the direct link at once"):
        alpha.succeed("ip route add blackhole 192.168.7.20/32")
        since = start_again(alpha, server, "${machineKey}")
        server.wait_until_succeeds(f"journalctl -u island-machine --since @{since} | grep -qF 'the hub lists {alpha_key} as started again'", timeout=40)
        server.succeed(f"! wg show island allowed-ips | grep -F '{alpha_key}' | grep -q '{alpha_address}/32'")
        alpha.succeed("ip route del blackhole 192.168.7.20/32")
        alpha.wait_until_succeeds("ping -c1 -W1 10.20.0.2", timeout=20)
        direct(alpha, "${machineKey}", "10.20.0.2", "192.168.7.20", within=120)
        server.wait_until_succeeds(f"wg show island allowed-ips | grep -F '{alpha_key}' | grep -q '{alpha_address}/32'", timeout=60)
        alpha.succeed("ping -c3 -W2 10.20.0.2")
  '';

  descriptor = ''
    import base64
    import hashlib

    def fields(data):
        at = 0
        while at < len(data):
            tag, at = varint(data, at)
            size, at = varint(data, at)
            yield tag >> 3, data[at:at + size]
            at += size

    def varint(data, at):
        value, shift = 0, 0
        while True:
            byte = data[at]
            at += 1
            value |= (byte & 0x7F) << shift
            shift += 7
            if byte < 0x80:
                return value, at

    def deliver_from_edge(signed):
        body = shlex.quote(json.dumps({"roster": signed}))
        return edge.execute(f"echo {body} | ${pkgs.grpcurl}/bin/grpcurl -plaintext -max-time 10 -import-path ${protocol.proto} -proto island/v1/island.proto -d @ 10.20.0.1:740 island.v1.Hub/Deliver")[0]

    with subtest("a machine added to the descriptor waits for two lock keys, and the edge cannot push it through"):
        alpha.fail("wg show island peers | grep -qF '${machineKey}'")
        held = alpha.succeed("sha256sum /root/network").split()[0]
        approved = edge.succeed("island-coordinator invite | awk '/^invite/ {print $2}'").strip().split("&network=")[1]
        edge.succeed(f"echo {described} > /var/lib/island/network.json && systemctl restart island-coordinator")
        edge.wait_for_unit("island-coordinator.service")
        edge.wait_until_succeeds("journalctl -u island-coordinator | grep -q 'Adds machine server · 10.20.0.2'", timeout=30)
        assert edge.succeed("island-coordinator invite | awk '/^invite/ {print $2}'").strip().split("&network=")[1] == approved
        hub.succeed("echo yes | island network --trust ${trustFile} --lock /root/lock --from /root/started.json --out /root/proposal propose --network /root/with-server.json | grep -q 'signed once'")
        version = hub.succeed("journalctl -u island-agent | grep -o 'roster version [0-9]* accepted' | tail -1").strip()
        proposal = dict(fields(base64.b64decode(hub.succeed("base64 -w0 /root/proposal"))))
        signed = {"roster": base64.b64encode(proposal[1]).decode(), "signer": base64.b64encode(proposal[2]).decode(), "ed25519Signature": base64.b64encode(proposal[3]).decode(), "mlDsaSignature": base64.b64encode(proposal[4]).decode(), "network": base64.b64encode(proposal[6]).decode()}
        assert deliver_from_edge(signed) != 0
        second = hashlib.sha256(base64.b64decode("${fixtures.secondLockEd25519}") + base64.b64decode("${fixtures.secondLockMlDsa}")).digest()
        forged = dict(signed, countersignatures=[{"signer": base64.b64encode(second).decode(), "ed25519Signature": signed["ed25519Signature"], "mlDsaSignature": signed["mlDsaSignature"]}])
        assert deliver_from_edge(forged) != 0
        hub.succeed("journalctl -u island-agent | grep -q 'a roster was refused: Incomplete'")
        assert hub.succeed("journalctl -u island-agent | grep -o 'roster version [0-9]* accepted' | tail -1").strip() == version
        alpha.succeed(f"[ \"$(sha256sum /root/network | cut -d' ' -f1)\" = '{held}' ]")
        alpha.fail("wg show island peers | grep -qF '${machineKey}'")

    with subtest("approved by a second lock key, the new descriptor reaches members that joined from an invitation"):
        hub.succeed("echo yes | island network --trust ${trustFile} --lock /root/second --from /root/started.json approve --proposal /root/proposal | grep -q 'the hub took roster version'")
        for machine in [alpha, beta]:
            machine.wait_until_succeeds("journalctl -u island-follow | grep -q 'the roster names another network descriptor: following it'", timeout=120)
            machine.fail(f"[ \"$(sha256sum /root/network | cut -d' ' -f1)\" = '{held}' ]")
        # The edge restarted, so the hub reopens its stream to it at its one backstop; the edge takes the roster then.
        taken = hub.succeed("journalctl -u island-agent | grep -o 'roster version [0-9]* accepted' | tail -1 | grep -o '[0-9][0-9]*'").strip()
        edge.wait_until_succeeds(f"journalctl -u island-coordinator | grep -q 'roster version {taken} admits'", timeout=60)
        edge.wait_until_succeeds(f"island-coordinator invite | awk '/^invite/ {{print $2}}' | grep -qv 'network={approved}'", timeout=60)
  '';

  machineLinked = ''
    with subtest("a member links directly with a machine that takes part, which the host configures"):
        direct(alpha, "${machineKey}", "10.20.0.2", "192.168.7.20")
        server.wait_until_succeeds(f"wg show island allowed-ips | grep -F '{alpha_key}' | grep -q '{alpha_address}/32'", timeout=120)
        alpha.succeed("ping -c3 -W2 10.20.0.2")
        server.succeed("wg show island allowed-ips | grep -F '${hubKey}' | grep -q '10.20.0.0/24'")
        server.succeed("ping -c1 -W2 10.20.0.1")
  '';

  fallback = ''
    with subtest("with the local path blocked, members fall back through home"):
        for rule in ["INPUT -s 192.168.7.22 -p udp", "OUTPUT -d 192.168.7.22 -p udp"]:
            alpha.succeed(f"iptables -I {rule} -j DROP")
        through_home(alpha, beta_key, beta_address)
        through_home(beta, alpha_key, alpha_address)
        alpha.wait_until_succeeds(f"ping -c1 -W2 {beta_address}", timeout=60)
        for rule in ["INPUT -s 192.168.7.22 -p udp", "OUTPUT -d 192.168.7.22 -p udp"]:
            alpha.succeed(f"iptables -D {rule} -j DROP")
        direct(alpha, beta_key, beta_address, "192.168.7.22", within=300)
        alpha.succeed(f"ping -c3 -W2 {beta_address}")
  '';

  chain = ''
    with subtest("a device whose pins predate a change to the lock keys is approved through the edge alone"):
        hub.succeed("island lock-keygen --recovery --out /root/recovery --name recovery")
        hub.succeed("[ \"$(stat -c %a /root/recovery/phrase)\" = 600 ] && [ ! -e /root/recovery/ed25519.key ] && [ ! -e /root/recovery/ml-dsa.key ]")
        hub.succeed("echo yes | island roster --trust ${trustFile} --lock /root/lock --lock /root/second trust-lock --key /root/recovery --recovery")
        latest = int(hub.succeed("journalctl -u island-agent | grep -o 'roster version [0-9]* accepted' | tail -1 | grep -o '[0-9][0-9]*'").strip())
        edge.wait_until_succeeds(f"journalctl -u island-coordinator | grep -q 'roster version {latest} admits'", timeout=60)
        database = "/var/lib/island/members.db"
        edge.succeed(f"systemctl stop island-coordinator && sqlite3 {database} 'DELETE FROM rosters WHERE version < {latest}' && systemctl start island-coordinator")
        edge.wait_for_unit("island-coordinator.service")
        hub.wait_until_succeeds("journalctl -u island-agent | grep -q 'handed the edge roster version 1$'", timeout=120)
        edge.succeed(f"[ \"$(sqlite3 {database} 'SELECT COUNT(*) FROM rosters')\" = {latest} ]")
        gamma.succeed("iptables -I OUTPUT -d 10.20.0.1 -p tcp --dport 740 -j REJECT --reject-with tcp-reset")
        gamma_key, gamma_address = enrol(gamma, "gamma")
        gamma.wait_until_succeeds(f"journalctl -u island-follow | grep -q 'roster version {latest + 1} accepted'", timeout=180)
        gamma.succeed("journalctl -u island-follow | grep -q 'roster version 1 accepted'")
        edge.succeed(f"journalctl -u island-coordinator | grep -q 'History from {gamma_address}$'")
        gamma.succeed("iptables -D OUTPUT -d 10.20.0.1 -p tcp --dport 740 -j REJECT --reject-with tcp-reset")
        gamma.wait_until_succeeds("ping -c1 -W1 10.20.0.1", timeout=150)
        hub.succeed(f"(echo yes; cat /root/recovery/phrase) | island roster --trust ${trustFile} --phrase rename --public-key '{gamma_key}' --name delta")
        hub.wait_until_succeeds(f"journalctl -u island-agent | grep -q 'roster version {latest + 2} accepted'", timeout=60)
  '';

  dialled = ''
    import time

    with subtest("a member that cannot reach home's public endpoint is dialled by home on the LAN"):
        hub.succeed("ip route replace 192.168.7.0/24 dev eth2 src 192.168.7.5")
        blocks = ["OUTPUT -d 203.0.113.1 -p udp", "INPUT -s 203.0.113.1 -p udp"]
        since = hub.succeed("date +%s").strip()
        for rule in blocks:
            alpha.succeed(f"iptables -I {rule} -j DROP")
        blocked = time.monotonic()
        hub.wait_until_succeeds(f"journalctl -u island-agent --since @{since} | grep -q 'dialling alpha on 192.168.7.21:'", timeout=240)
        hub.wait_until_succeeds(f"journalctl -u island-agent --since @{since} | grep -q 'alpha answered on 192.168.7.21:'", timeout=max(1, int(240 - (time.monotonic() - blocked))))
        alpha.wait_until_succeeds("wg show island endpoints | grep -F '${hubKey}' | grep -q '192.168.7.5:51820'", timeout=max(1, int(240 - (time.monotonic() - blocked))))
        alpha.wait_until_succeeds("ping -c1 -W2 10.20.0.1", timeout=max(1, int(240 - (time.monotonic() - blocked))))
        assert time.monotonic() - blocked < 240, time.monotonic() - blocked
        for rule in blocks:
            alpha.succeed(f"iptables -D {rule} -j DROP")
        alpha.succeed("ping -c3 -W2 10.20.0.1")
        alpha.sleep(30)
        alpha.succeed("ping -c3 -W2 10.20.0.1")
  '';

  natLinked = ''
    with subtest("two members behind two NAT routers link directly through the public endpoints the hub saw"):
        far.wait_until_succeeds("iptables -t nat -S | grep -q MASQUERADE", timeout=120)
        delta_key, delta_address = enrol(delta, "delta")
        delta.wait_until_succeeds("ping -c1 -W1 10.20.0.1", timeout=150)
        hub.wait_until_succeeds(f"wg show island endpoints | grep -F '{delta_key}' | grep -q '203.0.113.10:'", timeout=60)
        direct(alpha, delta_key, delta_address, "203.0.113.10")
        direct(delta, alpha_key, alpha_address, "203.0.113.9")
        alpha.succeed(f"ping -c3 -W2 {delta_address}")

    with subtest("behind a NAT that maps each destination to its own port, members fall back through home"):
        since = alpha.succeed("date +%s").strip()
        far.succeed("iptables -t nat -I POSTROUTING -o eth1 -j MASQUERADE --random-fully && ${pkgs.conntrack-tools}/bin/conntrack -F")
        through_home(alpha, delta_key, delta_address)
        through_home(delta, alpha_key, alpha_address)
        alpha.wait_until_succeeds(f"journalctl -u island-follow --since @{since} | grep -qF 'trying {delta_key} at 203.0.113.10:'", timeout=120)
        alpha.wait_until_succeeds(f"ping -c1 -W2 {delta_address}", timeout=60)
        delta.sleep(60)
        alpha.fail(f"wg show island allowed-ips | grep -F '{delta_key}' | grep -q '{delta_address}/32'")
        delta.fail(f"wg show island allowed-ips | grep -F '{alpha_key}' | grep -q '{alpha_address}/32'")
        alpha.succeed(f"ping -c3 -W2 {delta_address}")
  '';

  # Its router gives every destination a port of its own, so it has no direct link with anybody.
  apart = ''
    far.wait_until_succeeds("iptables -t nat -S | grep -q MASQUERADE", timeout=120)
    far.succeed("iptables -t nat -I POSTROUTING -o eth1 -j MASQUERADE --random-fully && ${pkgs.conntrack-tools}/bin/conntrack -F")
    names = "--names /var/lib/island-names/members"
    for machine in [alpha, delta]:
        machine.wait_for_unit("dnsmasq.service")
    delta_key, delta_address = enrol(delta, "delta")
  '';

  standby = ''
    def psk(peer):
        return f"wg show island preshared-keys | grep -F '{peer}' | cut -f2"

    def agree(_):
        ours, theirs = alpha.succeed(psk(delta_key)).strip(), delta.succeed(psk(alpha_key)).strip()
        return ours if ours == theirs and ours not in ("", "(none)") else None

    def through_the_edge(machine, key, address):
        machine.wait_until_succeeds(f"wg show island endpoints | grep -F '{key}' | grep -q '203.0.113.3:75' && wg show island allowed-ips | grep -F '{key}' | grep -q '{address}/32'", timeout=300)

    pair = [(alpha, delta_key, delta_address, "delta"), (delta, alpha_key, alpha_address, "alpha")]

    with subtest("two members that have no direct link go through home, by name, and the edge carries nothing"):
        for machine, key, address, name in pair:
            machine.wait_until_succeeds(f"ping -c1 -W2 {name}.island", timeout=150)
            machine.fail(f"wg show island allowed-ips | grep -F '{key}' | grep -q '{address}/32'")
        retry(lambda _: agree(_) is not None, timeout_seconds=60)
        edge.fail("ss -Huln | grep -q ':75'")

    with subtest("home dies, and the two reach each other by name through the edge"):
        hub.succeed("sync")
        hub.crash()
        for machine, key, address, name in pair:
            through_the_edge(machine, key, address)
        for machine, _, _, name in pair:
            machine.wait_until_succeeds(f"ping -c1 -W2 {name}.island", timeout=60)
            machine.succeed("journalctl -u island-follow | grep -q 'through the edge, sealed, to '")
            machine.fail("ping -c1 -W2 10.20.0.1")
        edge.succeed("journalctl -u island-coordinator | grep -q 'home is silent: the edge carries sealed packets between members'")

    with subtest("the two replace their post-quantum key without home, and the edge has neither it nor what they say"):
        retry(lambda _: agree(_) is not None, timeout_seconds=60)
        first = agree(None)
        # A key is replaced when it is two minutes old, and then the two have to agree.
        retry(lambda _: agree(_) not in (None, first), timeout_seconds=240)
        for key in (first, alpha.succeed(psk(delta_key)).strip()):
            edge.fail(f"wg show island preshared-keys | grep -qF '{key}'")
            edge.fail(f"grep -rqF '{key}' /var/lib/island /run/island")
        edge.succeed("systemd-run --unit capture ${pkgs.tcpdump}/bin/tcpdump -i eth1 -U -w /root/carried udp portrange 7500-7599")
        edge.wait_until_succeeds("journalctl -u capture | grep -q 'listening on'", timeout=30)
        marker = "69736c616e642d6d61726b"
        alpha.succeed(f"ping -c5 -s 200 -p {marker} delta.island")
        edge.succeed("systemctl stop capture")
        assert int(edge.succeed("stat -c %s /root/carried").strip()) > 5 * 200
        edge.fail("grep -qa 'island-mark' /root/carried")

    with subtest("a stranger hears nothing from a passage"):
        port = int(alpha.succeed(f"wg show island endpoints | grep -F '{delta_key}' | grep -o ':75[0-9][0-9]'").strip()[1:])
        assert "" == router.succeed(f"echo hello | timeout 3 ${pkgs.libressl.nc}/bin/nc -u -s 203.0.113.9 -w2 203.0.113.3 {port} || true").strip()

    with subtest("a coordinator that starts again finds its place"):
        since = edge.succeed("date +%s").strip()
        edge.succeed("systemctl restart island-coordinator")
        edge.wait_until_succeeds(f"journalctl -u island-coordinator --since @{since} | grep -q 'home is silent'", timeout=120)
        alpha.wait_until_succeeds("ping -c1 -W2 delta.island", timeout=300)
        delta.wait_until_succeeds("ping -c1 -W2 alpha.island", timeout=60)

    with subtest("home is back, everything goes through it again, and the edge stands down"):
        hub.start()
        hub.wait_for_unit("island-agent.service")
        ${lib.optionalString (
          clock != 1
        ) ''hub.succeed("date -s @" + edge.succeed("date +%s").strip())''}
        hub.succeed("mkdir -p /run/island-test && echo 203.0.113.1 > /run/island-test/address")
        for machine, key, address, name in pair:
            machine.wait_until_succeeds("ping -c1 -W1 10.20.0.1", timeout=300)
            through_home(machine, key, address)
        for machine, _, _, name in pair:
            machine.wait_until_succeeds(f"ping -c1 -W2 {name}.island", timeout=60)
        edge.wait_until_succeeds("journalctl -u island-coordinator | grep -q 'the edge stands down'", timeout=420)
        edge.wait_until_fails("ss -Huln | grep -q ':75'", timeout=10)
        for machine, _, _, name in pair:
            machine.wait_until_succeeds(f"ping -c3 -W2 {name}.island", timeout=30)
  '';

  machineLeaves = ''
    with subtest("a machine that stops taking part leaves its neighbours, and home still reaches it"):
        server.succeed("systemctl stop island-machine")
        server.fail(f"wg show island peers | grep -qF '{alpha_key}'")
        server.succeed("wg show island peers | grep -qF '${hubKey}'")
        server.succeed("ping -c1 -W2 10.20.0.1")
        through_home(alpha, "${machineKey}", "10.20.0.2")
        alpha.wait_until_succeeds("ping -c1 -W2 10.20.0.2", timeout=60)
  '';
in
{
  island-lan-direct-vm = runTest {
    name = "island-lan-direct";
    inherit nodes;
    testScript = lib.concatStringsSep "\n" [
      setup
      (enrolled [
        "alpha"
        "beta"
      ])
      linked
      hairpin
      fallback
      startedAgain
    ];
  };

  island-lan-dialled-vm = runTest {
    name = "island-lan-dialled";
    nodes = removeAttrs nodes [ "beta" ] // {
      gamma = lanMember "192.168.7.23";
    };
    testScript = lib.concatStringsSep "\n" [
      setup
      (enrolled [ "alpha" ])
      chain
      dialled
    ];
  };

  island-nat-direct-vm = runTest {
    name = "island-nat-direct";
    nodes = removeAttrs nodes [ "beta" ] // {
      router = {
        imports = [ nodes.router ];
        networking.firewall.enable = lib.mkForce true;
      };
      far = farRouter;
      delta = farMember;
    };
    testScript = lib.concatStringsSep "\n" [
      setup
      (enrolled [ "alpha" ])
      natLinked
    ];
  };

  # Home is switched off, and two members behind routers of their own go on through the edge.
  island-standby-vm = runTest {
    name = "island-standby";
    nodes =
      let
        resolving = {
          networking.nameservers = [ "127.0.0.1" ];
          services.dnsmasq = {
            enable = true;
            settings = {
              hostsdir = "/var/lib/island-names";
              no-resolv = true;
            };
          };
          systemd.tmpfiles.rules = [ "d /var/lib/island-names 0755 root root" ];
        };
      in
      {
        inherit (nodes) hub server;
        edge = {
          imports = [ nodes.edge ];
          services.island.coordinator.standby = {
            first = 7500;
            last = 7599;
          };
        };
        router = {
          imports = [ nodes.router ];
          networking.firewall.enable = lib.mkForce true;
        };
        far = farRouter;
        alpha.imports = [
          nodes.alpha
          resolving
        ];
        delta.imports = [
          farMember
          resolving
        ];
      };
    testScript = lib.concatStringsSep "\n" [
      setup
      apart
      (enrolled [ "alpha" ])
      standby
    ];
  };

  island-lan-machine-vm = runTest {
    name = "island-lan-machine";
    inherit nodes;
    testScript = lib.concatStringsSep "\n" [
      setup
      (enrolled [
        "alpha"
        "beta"
      ])
      descriptor
      machineLinked
      machineStartedAgain
      machineLeaves
    ];
  };
}
