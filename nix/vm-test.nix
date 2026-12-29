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
    lockKeys
    trustFile
    bring
    ;

  join = fixtures.joinWith "island";

  common = island: {
    imports = [ module ];
    networking.firewall.enable = false;
    # The members' interface is made by hand here. Without this, which the module's helper sets too, a
    # member that wakes loses the route to the island when the DHCP client reloads.
    networking.dhcpcd.denyInterfaces = [ "island" ];
    environment.systemPackages = [
      pkgs.wireguard-tools
      pkgs.jq
      island
    ];
  };

  wireguard = address: privateKey: peers: {
    networking.wireguard.interfaces.island = {
      ips = [ "${address}/24" ];
      listenPort = 51820;
      privateKeyFile = toString (pkgs.writeText "island-key" privateKey);
      inherit peers;
    };
  };

  fast = import ./fast-clock.nix { inherit lib pkgs; };

  nodes = {
    edge =
      { nodes, ... }:
      {
        imports = [
          (common programs.edge)
          (wireguard "10.20.0.3" "aCld4d6KT8hjXrtdwejZBBHcEWjxnUN1P7DUKahVrlY=" [
            {
              publicKey = hubKey;
              presharedKeyFile = linkKey;
              allowedIPs = [ "10.20.0.1/32" ];
            }
          ])
        ];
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
          edgeHost = nodes.edge.networking.primaryIPAddress;
          pool = {
            first = "10.20.0.10";
            last = "10.20.0.20";
          };
          limited.guest = "10.20.0.18";
          dns = "10.20.0.1";
          enrolment.tls = false;
          hubPresharedKeyFile = linkKey;
          network = "/var/lib/island/network.json";
          inherit lockKeys;
        };
      };

    hub =
      { nodes, ... }:
      {
        imports = [
          (common programs.hub)
          (wireguard "10.20.0.1" "yHGQiWzp1oiF2HFnsxsREDfb3dqHOaRiNW1PlH/j82M=" [
            {
              publicKey = edgeKey;
              presharedKeyFile = linkKey;
              allowedIPs = [ "10.20.0.3/32" ];
              endpoint = "${nodes.edge.networking.primaryIPAddress}:51820";
              persistentKeepalive = 1;
            }
          ])
        ];
        services.island.agent = {
          enable = true;
          package = programs.hub;
          coordinator = "10.20.0.3";
          hubAddress = "10.20.0.1";
          rotateEvery = 10;
          publicAddressSources = [ "file:///run/island-test/address" ];
          edgePresharedKeyFile = linkKey;
          inherit lockKeys;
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
          ];
          name = "gateway";
          limited.guest = "10.20.0.18";
          services = [
            {
              address = "10.20.0.1";
              name = "notes";
              url = "https://notes.island.example";
            }
            {
              address = "10.20.0.3";
              name = "wiki";
              url = "https://wiki.island.example";
              limited = [ "guest" ];
            }
          ];
        };
      };

    member = common programs.member;
    laptop = common programs.member;
    guest = common programs.member;
  };

  start = ''
    start_all()
    edge.wait_for_unit("island-coordinator.service")
    hub.wait_for_unit("island-agent.service")
    edge.wait_until_succeeds("journalctl -u island-coordinator | grep -q 'the hub moved'", timeout=60)
    hub.succeed("cp -r ${lockFiles} /root/lock && chmod -R u+w /root/lock")
    hub.succeed("mkdir -p /run/island-test && ip -4 -o addr show eth1 | awk '{print $4}' | cut -d/ -f1 > /run/island-test/address")
    kem = edge.succeed("base64 -w0 /var/lib/island/enrolment-kem/kem.pub").strip()
    hub.wait_for_file("/var/lib/island-agent/signing/ml-dsa.pub")
    signing = {part: hub.succeed(f"base64 -w0 /var/lib/island-agent/signing/{part}.pub").strip() for part in ["ed25519", "ml-dsa"]}

    def follow(machine):
        machine.succeed("mkdir -p /root/signing")
        for part, value in signing.items():
            machine.succeed(f"echo {value} | base64 -d > /root/signing/{part}.pub")
        machine.succeed("systemd-run --unit island-follow --setenv=PATH=/run/current-system/sw/bin island follow --host 10.20.0.3 --port 7400 --interface island --hub-key ${hubKey} --edge-key ${edgeKey} --rotate-every 10 --hub-signing /root/signing --trust ${trustFile} --edge-base $(jq -r .edge.presharedKey /root/membership.json)")

    edge_ip = edge.succeed("ip -4 -o addr show eth1 | awk '{print $4}' | cut -d/ -f1").strip()
    network = {
        "host": edge_ip,
        "port": 7443,
        "certificate": "",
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
        "lockKeys": json.loads('${builtins.toJSON lockKeys}'),
    }

    def publish(described):
        edge.succeed(f"echo {shlex.quote(json.dumps(described))} > /var/lib/island/network.json")

    def invitation():
        return edge.succeed("island-coordinator invite | awk '/^invite/ {print $2}'").strip()

    def enrol_by_invite(machine, name):
        machine.succeed("wg genkey > /root/key && chmod 600 /root/key")
        machine.succeed(f"island join --invite '{invitation()}' --name {name} --public-key \"$(wg pubkey < /root/key)\" --network /root/network > /root/membership.json")
        machine.succeed("${bring} /root/membership.json /root/key")
        machine.succeed("systemd-run --unit island-follow --setenv=PATH=/run/current-system/sw/bin island follow --network /root/network --interface island --rotate-every 10 --edge-base $(jq -r .edge.presharedKey /root/membership.json)")
        return machine.succeed("wg pubkey < /root/key").strip()

    def roster(lock, change):
        return f"echo yes | island roster --trust ${trustFile} --lock {lock} {change}"

    def approve(machine, key, name, membership="/root/membership.json", lock="/root/lock"):
        address = machine.succeed(f"jq -r .address {membership}").strip()
        return roster(lock, f"approve --public-key '{key}' --name {name} --address {address}")

    def enrol(machine, name):
        code = edge.succeed("island-coordinator invite | awk '/^code/ {print $2}'").strip()
        machine.succeed("wg genkey > /root/key && chmod 600 /root/key")
        machine.succeed(f"${join} /root/key {name} --edge-kem {kem} --code {code} > /root/membership.json")
        machine.succeed("${bring} /root/membership.json /root/key")
        follow(machine)
        return machine.succeed("wg pubkey < /root/key").strip()
  '';

  invited = ''
    with subtest("a device without pins refuses a network the edge altered, and joins from the invitation alone"):
        publish(network)
        genuine = invitation()
        assert genuine.startswith("island:enrol?code="), genuine
        digest = genuine.split("&network=")[1]
        publish(dict(network, lockKeys=[]))
        altered = invitation()
        assert altered.split("&network=")[1] != digest
        forged = altered.split("&network=")[0] + "&network=" + digest
        laptop.succeed("wg genkey > /root/key && chmod 600 /root/key")
        refused = laptop.fail(f"island join --invite '{forged}' --name laptop --public-key \"$(wg pubkey < /root/key)\" --network /root/network 2>&1")
        assert "not the one the invitation names" in refused, refused
        laptop.fail("test -e /root/network")
        edge.fail("journalctl -u island-coordinator | grep -q 'enrolled laptop'")
        publish(network)
        laptop.fail(f"island join --invite '{genuine.replace('code=', 'code=0')}' --name laptop --public-key \"$(wg pubkey < /root/key)\" --network /root/network")
        laptop.fail("test -e /root/network")

    with subtest("an enrolled device waits: it reaches the edge, not the hub, until a lock key admits it"):
        member_key = enrol(member, "member")
        member.wait_until_succeeds("ping -c1 -W1 10.20.0.3", timeout=60)
        member.fail("ping -c2 -W1 10.20.0.1")
        hub.fail(f"wg show island peers | grep -qF '{member_key}'")
        hub.succeed(approve(member, member_key, "member"))
        hub.wait_until_succeeds(f"wg show island peers | grep -qF '{member_key}'", timeout=30)
        member.wait_until_succeeds("ping -c1 -W1 10.20.0.1", timeout=150)
        hub.wait_until_succeeds("grep -q ' member.island$' /var/lib/island-names/members", timeout=30)
        again = edge.succeed("island-coordinator invite | awk '/^code/ {print $2}'").strip()
        member.fail(f"${join} /root/key member --edge-kem {kem} --code {again}")

    with subtest("a roster signed by an untrusted lock key changes nothing"):
        laptop_key = enrol_by_invite(laptop, "laptop")
        hub.succeed("island lock-keygen --out /root/rogue --name rogue")
        hub.fail(approve(laptop, laptop_key, "laptop", lock="/root/rogue"))
        laptop.wait_until_succeeds("ping -c1 -W1 10.20.0.3", timeout=60)
        laptop.fail("ping -c2 -W1 10.20.0.1")
        hub.fail(f"wg show island peers | grep -qF '{laptop_key}'")
        hub.succeed("journalctl -u island-agent | grep -q 'roster version 1 accepted'")

    with subtest("a member started from its network file rejoins the edge on start and again on a link change"):
        laptop_address = laptop.succeed("jq -r .address /root/membership.json").strip()
        rejoined = f"journalctl -u island-coordinator | grep -c 'the link to {laptop_address} rejoined on its base key'"
        edge.wait_until_succeeds(f"test $({rejoined}) -ge 1", timeout=30)
        laptop.succeed("sleep 2 && ip link add rejoin0 type dummy && ip link set rejoin0 up")
        edge.wait_until_succeeds(f"test $({rejoined}) -ge 2", timeout=30)
        laptop.succeed("ip link del rejoin0")
        laptop.wait_until_succeeds("ping -c1 -W1 10.20.0.3", timeout=30)

    with subtest("an island machine's key cannot be enrolled"):
        code = edge.succeed("island-coordinator invite | awk '/^code/ {print $2}'").strip()
        laptop.fail(f"island join --host edge --port 7443 --edge-kem {kem} --name sneaky --public-key ${hubKey} --code {code}")
        edge.succeed("wg show island allowed-ips | grep -F '${hubKey}' | grep -q '10.20.0.1/32'")
  '';

  moved = ''
    with subtest("when the hub's address changes, the member follows it within seconds"):
        old = hub.succeed("ip -4 -o addr show eth1 | awk '{print $4}'").strip()
        network_asks = "journalctl -u island-agent | grep -c 'asking for the hub.s public address after a network change'"
        asks_before = int(hub.succeed(f"{network_asks} || true").strip())
        hub.succeed(f"ip addr del {old} dev eth1 && ip addr add 192.168.1.50/24 dev eth1 && echo 192.168.1.50 > /run/island-test/address")
        member.succeed("wg set island peer ${hubKey} endpoint 192.168.1.250:51820")
        member.wait_until_succeeds("wg show island endpoints | grep -q '${hubKey}.*192.168.1.50:51820'", timeout=90)
        member.wait_until_succeeds("ping -c1 -W1 10.20.0.1", timeout=30)
        hub.wait_until_succeeds(f"test $({network_asks}) -gt {asks_before}", timeout=30)
  '';

  named = ''
    with subtest("approved members are named on the hub and reach each other directly"):
        hub.succeed(approve(laptop, laptop_key, "laptop"))
        laptop.wait_until_succeeds("ping -c1 -W1 10.20.0.1", timeout=150)
        hub.wait_until_succeeds("grep -q ' laptop.island$' /var/lib/island-names/members", timeout=30)
        laptop_address = laptop.succeed("jq -r .address /root/membership.json").strip()
        laptop_eth = laptop.succeed("ip -4 -o addr show eth1 | awk '{print $4}' | cut -d/ -f1").strip()
        member.wait_until_succeeds(f"wg show island allowed-ips | grep -F '{laptop_key}' | grep -q '{laptop_address}/32'", timeout=90)
        member.succeed(f"wg show island endpoints | grep -F '{laptop_key}' | grep -q '{laptop_eth}:'")
        member_address = member.succeed("jq -r .address /root/membership.json").strip()
        laptop.wait_until_succeeds(f"wg show island allowed-ips | grep -F '{member_key}' | grep -q '{member_address}/32'", timeout=30)
        member.wait_until_succeeds(f"ping -c1 -W2 {laptop_address}", timeout=30)
        laptop.succeed(f"ping -c1 -W2 {member_address}")

    with subtest("a member renamed by a signed roster goes by its new name on the hub"):
        hub.succeed(roster("/root/lock", f"rename --public-key '{laptop_key}' --name 'Laptop Two'"))
        hub.wait_until_succeeds("grep -q ' laptop-two.island$' /var/lib/island-names/members", timeout=30)
        hub.fail("grep -q ' laptop.island$' /var/lib/island-names/members")
        hub.fail(roster("/root/lock", f"rename --public-key '{laptop_key}' --name member"))
        member.succeed(f"ping -c1 -W2 {laptop_address}")

    def accepted_at(machine, unit, version):
        line = machine.succeed(f"journalctl -u {unit} -o short-unix | grep 'roster version {version} accepted' | head -1").split()
        return float(line[0])

    # The VMs' clocks are not one clock, and may run faster than the test driver's: each is read against that one,
    # best of five reads by round trip, and a time on it is moved onto the driver's. The offset is known to within
    # half the round trip, so the lag asserted below is the most it can be.
    def on_the_drivers_clock(machine, moment):
        reads = []
        for _ in range(5):
            before = time.time()
            there = float(machine.succeed("date +%s.%N"))
            after = time.time()
            reads.append((after - before, (before + after) / 2, there))
        trip, here, there = min(reads)
        return here - (there - moment) / ${toString clock}, trip / 2

    with subtest("a roster change reaches every member within 1 s of the hub taking it"):
        hub.succeed(roster("/root/lock", f"rename --public-key '{laptop_key}' --name 'Laptop Three'"))
        version = hub.succeed("journalctl -u island-agent | grep -o 'roster version [0-9]* accepted' | tail -1 | grep -o '[0-9][0-9]*'").strip()
        taken, hub_error = on_the_drivers_clock(hub, accepted_at(hub, "island-agent", version))
        for machine in [member, laptop]:
            machine.wait_until_succeeds(f"journalctl -u island-follow | grep -q 'roster version {version} accepted'", timeout=10)
            accepted, error = on_the_drivers_clock(machine, accepted_at(machine, "island-follow", version))
            lag = accepted - taken
            most = lag + error + hub_error
            print(f"{machine.name} took roster version {version} {lag:.3f} s after the hub (at most {most:.3f} s, clocks read to within {error + hub_error:.3f} s)")
            assert most <= 1, f"{machine.name} took the roster up to {most:.3f} s after the hub"
  '';

  keys = ''
    def psk(peer):
        return f"$(wg show island preshared-keys | grep -F '{peer}' | cut -f2)"

    def agree(left, left_peer, right, right_peer):
        _, theirs = right.execute(f"echo {psk(right_peer)}")
        status, _ = left.execute(f"[ -n '{theirs.strip()}' ] && [ \"{psk(left_peer)}\" = '{theirs.strip()}' ]")
        return status == 0
  '';

  rotated = ''
    with subtest("links to the edge rotate, and the member and hub agree a key the edge never held"):
        enrolled = edge.succeed(f"echo {psk(member_key)}").strip()
        linked = edge.succeed(f"echo {psk('${hubKey}')}").strip()
        first_hub = member.succeed("jq -r .hub.presharedKey /root/membership.json").strip()
        edge.wait_until_succeeds(f"[ \"{psk(member_key)}\" != '{enrolled}' ]", timeout=90)
        edge.wait_until_succeeds(f"[ \"{psk('${hubKey}')}\" != '{linked}' ]", timeout=90)
        hub.wait_until_succeeds(f"[ \"{psk(member_key)}\" != '{first_hub}' ]", timeout=90)
        member.wait_until_succeeds("journalctl -u island-follow | grep -q 'paired with the hub'", timeout=60)
        retry(lambda _: agree(member, "${edgeKey}", edge, member_key), timeout_seconds=60)
        retry(lambda _: agree(hub, "${edgeKey}", edge, "${hubKey}"), timeout_seconds=60)
        retry(lambda _: agree(member, "${hubKey}", hub, member_key), timeout_seconds=60)
        paired = hub.succeed(f"echo {psk(member_key)}").strip()
        edge.fail(f"grep -rqF '{paired}' /var/lib/island")
        member.wait_until_succeeds(
            "psk=$(mktemp) && wg show island preshared-keys | grep -F '${hubKey}' | cut -f2 > $psk"
            " && endpoint=$(wg show island endpoints | grep -F '${hubKey}' | cut -f2)"
            " && wg set island peer ${hubKey} remove"
            " && wg set island peer ${hubKey} preshared-key $psk endpoint $endpoint allowed-ips 10.20.0.0/24 persistent-keepalive 5"
            " && ping -c1 -W3 10.20.0.1",
            timeout=60,
        )

    with subtest("the hub's link heals after the edge falls back to the configured key"):
        edge.succeed("wg set island peer ${hubKey} preshared-key ${linkKey}")
        retry(lambda _: agree(hub, "${edgeKey}", edge, "${hubKey}"), timeout_seconds=90)
        hub.wait_until_succeeds("ping -c1 -W2 10.20.0.3", timeout=60)

    with subtest("a member whose hub key went stale on its side alone re-pairs through the edge on its identity"):
        member.succeed(
            "wg genpsk > /root/stale"
            " && endpoint=$(wg show island endpoints | grep -F '${hubKey}' | cut -f2)"
            " && wg set island peer ${hubKey} remove"
            " && wg set island peer ${hubKey} preshared-key /root/stale endpoint $endpoint allowed-ips 10.20.0.0/24 persistent-keepalive 5"
        )
        hub_since = hub.succeed("date +%s").strip()
        member_since = member.succeed("date +%s").strip()
        member.fail("ping -c2 -W1 10.20.0.1")
        member.wait_until_succeeds(f"journalctl -u island-follow --since @{member_since} | grep -q 'paired with the hub'", timeout=60)
        retry(lambda _: agree(member, "${hubKey}", hub, member_key), timeout_seconds=30)
        member.wait_until_succeeds("ping -c1 -W2 10.20.0.1", timeout=30)
        hub.succeed(f"journalctl -u island-agent --since @{hub_since} | grep -qF 'paired with {member_key}'")
        hub.fail(f"journalctl -u island-agent --since @{hub_since} | grep -q 'a pair offer from .* was refused'")
  '';

  joined = ''
    with subtest("two members are in the island"):
        publish(network)
        member_key = enrol(member, "member")
        laptop_key = enrol_by_invite(laptop, "laptop")
        hub.succeed("island lock-keygen --out /root/rogue --name rogue")
        hub.fail(approve(laptop, laptop_key, "laptop", lock="/root/rogue"))
        hub.succeed(approve(member, member_key, "member"))
        hub.succeed(approve(laptop, laptop_key, "laptop"))
        for machine in [member, laptop]:
            machine.wait_until_succeeds("ping -c1 -W1 10.20.0.1", timeout=150)
        laptop_address = laptop.succeed("jq -r .address /root/membership.json").strip()
        member_address = member.succeed("jq -r .address /root/membership.json").strip()
  '';

  slept = ''
    def handshake(machine, peer):
        return int(machine.succeed(f"wg show island latest-handshakes | grep -F '{peer}' | cut -f2").strip() or "0")

    with subtest("a member that sleeps wakes whole: its links to the edge and home handshake, and home answers, within 5 s"):
        hub_link = edge.succeed(f"echo {psk('${hubKey}')}").strip()
        # A real sleep freezes the processes and thaws them on a clock already right again. The VM's clock is set
        # only after it runs on, so the member is frozen around the pause, as the kernel would freeze it.
        # WireGuard's own handshake log, so a slow wake shows which packet was lost.
        for machine in (laptop, hub):
            machine.succeed("mount -t debugfs none /sys/kernel/debug 2>/dev/null; echo 'module wireguard +p' > /sys/kernel/debug/dynamic_debug/control || true")
        laptop.succeed("systemctl freeze island-follow.service")
        laptop.send_monitor_command("stop")
        # Eleven minutes: past the edge's ten-minute backstop, while the hub's link to the edge rotates on.
        time.sleep(660)
        edge.succeed(f"[ \"{psk('${hubKey}')}\" != '{hub_link}' ]")
        edge_since = int(edge.succeed("date +%s"))
        laptop.send_monitor_command("cont")
        woke = time.monotonic()
        since = int(time.time())
        # A waking machine reads the time from its clock chip and thaws its processes; then logind says the sleep is
        # over. The suspend itself fails in the VM (its virtio devices refuse it), and logind sends
        # PrepareForSleep(false) all the same.
        laptop.succeed(f"date -s @{since} > /dev/null && systemctl thaw island-follow.service && (systemctl suspend || true)")
        laptop.send_monitor_command("system_wakeup")
        try:
            laptop.wait_until_succeeds(
                f"[ $(wg show island latest-handshakes | grep -F '${edgeKey}' | cut -f2) -ge {since} ]"
                f" && [ $(wg show island latest-handshakes | grep -F '${hubKey}' | cut -f2) -ge {since} ]"
                " && ping -c1 -W1 10.20.0.1",
                timeout=5,
            )
        except Exception:
            for machine in (laptop, hub):
                print(machine.succeed("dmesg --time-format=iso | grep -i wireguard | tail -n 60 || true"))
            raise
        whole = time.monotonic() - woke
        print(f"the laptop was whole {whole:.1f} s after waking")
        assert whole <= 5, f"the laptop was whole only {whole:.1f} s after waking"
        laptop.succeed(f"journalctl -u island-follow --since @{since} | grep -q 'rejoined the edge on the base key'")
        assert handshake(edge, laptop_key) >= edge_since
  '';

  invitations = ''
    with subtest("five wrong PINs close an invitation; a right PIN enrols a device that then waits"):
        quiet = edge.succeed("island-coordinator invite | awk '/^code/ {print $2}'").strip()
        pin = edge.succeed("island-coordinator invite --pin | awk '/^pin/ {print $2}'").strip()
        wrong = "0000" if pin != "0000" else "1111"
        member.succeed("wg genkey > /root/second && chmod 600 /root/second")
        for _ in range(5):
            member.fail(f"${join} /root/second spare --edge-kem {kem} --pin {wrong}")
        member.fail(f"${join} /root/second spare --edge-kem {kem} --pin {pin}")
        pin = edge.succeed("island-coordinator invite --pin | awk '/^pin/ {print $2}'").strip()
        member.succeed(f"${join} /root/second spare --edge-kem {kem} --pin {pin} > /root/second.json")
        second = member.succeed("wg pubkey < /root/second").strip()
        edge.succeed(f"wg show island peers | grep -qF '{second}'")
        hub.fail(f"wg show island peers | grep -qF '{second}'")
        edge.succeed(f"island-coordinator revoke --public-key '{second}'")
        edge.fail(f"wg show island peers | grep -qF '{second}'")
        laptop.succeed("wg genkey > /root/third && chmod 600 /root/third")
        laptop.succeed(f"${join} /root/third quiet --edge-kem {kem} --code {quiet} > /root/third.json")
        third = laptop.succeed("wg pubkey < /root/third").strip()
        edge.succeed(f"island-coordinator revoke --public-key '{third}'")
        for _ in range(10):
            laptop.execute(f"${join} /root/third flood --edge-kem {kem} --pin {wrong}")
        code = edge.succeed("island-coordinator invite | awk '/^code/ {print $2}'").strip()
        laptop.fail(f"${join} /root/third late --edge-kem {kem} --code {code}")

    with subtest("an invitation that names an address enrols there, and the edge alone names one"):
        edge.fail("island-coordinator invite --address 10.20.0.30")
        edge.fail(f"island-coordinator invite --address {member_address}")
        code = edge.succeed("island-coordinator invite --address 10.20.0.18 | awk '/^code/ {print $2}'").strip()
        edge.fail("island-coordinator invite --address 10.20.0.18")
        hub.succeed("wg genkey > /root/limited && chmod 600 /root/limited")
        hub.succeed(f"${join} /root/limited limited --edge-kem {kem} --code {code} > /root/limited.json")
        hub.succeed("[ \"$(jq -r .address /root/limited.json)\" = 10.20.0.18 ]")
        limited = hub.succeed("wg pubkey < /root/limited").strip()
        edge.succeed(f"wg show island allowed-ips | grep -F '{limited}' | grep -q '10.20.0.18/32'")
        edge.succeed(f"island-coordinator revoke --public-key '{limited}'")

    def call(machine, method, body):
        base = base64.b64decode(machine.succeed("jq -r .edge.presharedKey /root/membership.json").strip())
        unix = edge.succeed("date +%s").strip()
        prk = hmac.new(b"", base, hashlib.sha256).digest()
        key = hmac.new(prk, b"island/v1 calls\x01", hashlib.sha256).digest()
        path = f"/island.v1.Island/{method}"
        tag = hmac.new(key, b"island/v1 call\x00" + path.encode() + b"\x00" + unix.encode(), hashlib.sha256).hexdigest()
        return machine.execute(f"${pkgs.grpcurl}/bin/grpcurl -plaintext -max-time 10 -H 'island-call: {unix}.{tag}' -import-path ${protocol.proto} -proto island/v1/island.proto -d {shlex.quote(json.dumps(body))} 10.20.0.3:7400 island.v1.Island/{method}")

    def slots(machine):
        status, out = call(machine, "Members", {})
        assert status == 0, out
        return json.loads(out).get("limitedSlots", [])

    with subtest("a member invites a declared limited device by its name, and a joined one is not offered again"):
        assert slots(member) == [{"name": "guest", "address": "10.20.0.18"}], slots(member)
        status, _ = call(member, "Invite", {"slot": "stranger"})
        assert status != 0
        status, _ = call(member, "Invite", {"slot": "guest"})
        assert status == 0
        status, out = call(member, "Invite", {"slot": "guest", "pin": True})
        assert status == 0, out
        code = json.loads(out)["code"]
        status, _ = call(member, "Invite", {"address": "10.20.0.18"})
        assert status != 0
        hub.succeed(f"${join} /root/limited guest --edge-kem {kem} --code {code} > /root/guest.json")
        hub.succeed("[ \"$(jq -r .address /root/guest.json)\" = 10.20.0.18 ]")
        assert slots(member) == [], slots(member)
        status, _ = call(member, "Invite", {"slot": "guest"})
        assert status != 0
        limited_key = hub.succeed("wg pubkey < /root/limited").strip()
        edge.succeed(f"island-coordinator revoke --public-key '{limited_key}'")

    def directory(machine):
        return machine.succeed(
            "${pkgs.grpcurl}/bin/grpcurl -plaintext -max-time 10 -import-path ${protocol.proto} -proto island/v1/island.proto -d '{}' 10.20.0.1:740 island.v1.Hub/Directory"
            " | jq -r .directory.directory | base64 -d"
            " | ${pkgs.protobuf}/bin/protoc -I ${protocol.proto} --decode island.v1.Directory island/v1/island.proto"
        )

    def services(machine):
        return re.findall(r'services \{\s*address: "([^"]*)"\s*name: "([^"]*)"\s*url: "([^"]*)"', directory(machine))

    with subtest("the hub's own directory names the hub and lists the island's services, and a limited member's only those it may reach"):
        status, out = call(member, "Invite", {"slot": "guest"})
        assert status == 0, out
        code = json.loads(out)["code"]
        guest.succeed("wg genkey > /root/key && chmod 600 /root/key")
        guest.succeed(f"${join} /root/key guest --edge-kem {kem} --code {code} > /root/membership.json")
        guest.succeed("[ \"$(jq -r .address /root/membership.json)\" = 10.20.0.18 ]")
        guest.succeed("${bring} /root/membership.json /root/key")
        follow(guest)
        guest_key = guest.succeed("wg pubkey < /root/key").strip()
        hub.succeed(approve(guest, guest_key, "guest"))
        guest.wait_until_succeeds("ping -c1 -W1 10.20.0.1", timeout=150)
        everything = [("10.20.0.1", "notes", "https://notes.island.example"), ("10.20.0.3", "wiki", "https://wiki.island.example")]
        assert services(member) == everything, services(member)
        assert services(guest) == everything[1:], services(guest)
        assert 'hub_name: "gateway"' in directory(member), directory(member)
        hub.succeed(roster("/root/lock", f"remove --public-key '{guest_key}'"))
        hub.wait_until_succeeds(f"! wg show island peers | grep -qF '{guest_key}'", timeout=30)
        guest.succeed("systemctl stop island-follow")

    def watched(machine, seconds):
        _, out = machine.execute(
            f"${pkgs.grpcurl}/bin/grpcurl -plaintext -max-time {seconds} -import-path ${protocol.proto} -proto island/v1/island.proto -d '{{}}' 10.20.0.1:740 island.v1.Hub/WatchDirectory"
        )
        return [json.loads(message) for message in re.findall(r'^\{.*?^\}', out, re.M | re.S)]

    with subtest("Hub.WatchDirectory sends the signed directory at once and speaks again within 20 s"):
        first = watched(member, 3)
        assert len(first) == 1 and first[0]["directory"]["directory"], first
        assert len(watched(member, 24)) >= 2

    with subtest("only callers holding their link's key are served, whatever their island address"):
        hub.fail("runuser -u nobody -- ${pkgs.grpcurl}/bin/grpcurl -plaintext -max-time 5 -import-path ${protocol.proto} -proto island/v1/island.proto -d '{}' 10.20.0.3:7401 island.v1.Island/Members")
        hub.fail("${pkgs.grpcurl}/bin/grpcurl -plaintext -max-time 5 -H 'island-call: 1.00' -import-path ${protocol.proto} -proto island/v1/island.proto -d '{}' 10.20.0.3:7401 island.v1.Island/Members")
        member.fail("${pkgs.grpcurl}/bin/grpcurl -plaintext -max-time 5 -import-path ${protocol.proto} -proto island/v1/island.proto -d '{}' 10.20.0.3:7400 island.v1.Island/Members")
        member.fail("${pkgs.grpcurl}/bin/grpcurl -plaintext -max-time 5 -import-path ${protocol.proto} -proto island/v1/island.proto -d '{\"roster\": {\"roster\": \"CAE=\"}}' 10.20.0.1:740 island.v1.Hub/Deliver")
        hub.succeed("journalctl -u island-agent | grep -q 'a roster was refused: UnknownSigner'")
        edge.succeed("journalctl -u island-coordinator | grep -q 'enrolled'")

    with subtest("a change to the lock keys signed once is refused, and an untrusted recovery key signs nothing"):
        hub.succeed("island lock-keygen --out /root/recovery --name recovery")
        hub.fail(roster("/root/lock", "trust-lock --key /root/recovery --recovery"))
        spare = edge.succeed("island-coordinator invite | awk '/^code/ {print $2}'").strip()
        member.succeed("wg genkey > /root/fourth && chmod 600 /root/fourth")
        member.succeed(f"${join} /root/fourth fourth --edge-kem {kem} --code {spare} > /root/fourth.json")
        fourth = member.succeed("wg pubkey < /root/fourth").strip()
        hub.fail(approve(member, fourth, "fourth", membership="/root/fourth.json", lock="/root/recovery"))
        hub.fail(f"wg show island peers | grep -qF '{fourth}'")
        edge.succeed(f"island-coordinator revoke --public-key '{fourth}'")
  '';

  left = ''
    with subtest("a member leaves by a signed roster, not by a command"):
        hub.succeed("[ \"$(stat -c %a /var/lib/island-agent)\" = 700 ] && [ \"$(stat -c %a /var/lib/island-agent/pairs)\" = 600 ] && [ \"$(stat -c %a /var/lib/island-agent/confirmed)\" = 600 ] && [ \"$(stat -c %a /var/lib/island-names)\" = 755 ] && [ \"$(stat -c %a /var/lib/island-names/members)\" = 644 ]")
        edge.fail(f"island-coordinator revoke --public-key '{laptop_key}'")
        hub.succeed(roster("/root/lock", f"remove --public-key '{laptop_key}'"))
        hub.wait_until_succeeds(f"! wg show island peers | grep -qF '{laptop_key}'", timeout=30)
        edge.wait_until_succeeds(f"! wg show island peers | grep -qF '{laptop_key}'", timeout=60)
        member.succeed("ping -c1 -W2 10.20.0.1")

    with subtest("a member that missed rosters catches up from the hub's history"):
        member.succeed("systemctl kill -s STOP island-follow")
        spare = edge.succeed("island-coordinator invite | awk '/^code/ {print $2}'").strip()
        hub.succeed("wg genkey > /root/fifth && chmod 600 /root/fifth")
        hub.succeed(f"${join} /root/fifth fifth --edge-kem {kem} --code {spare} > /root/fifth.json")
        fifth = hub.succeed("wg pubkey < /root/fifth").strip()
        hub.succeed(approve(hub, fifth, "fifth", membership="/root/fifth.json"))
        hub.succeed(roster("/root/lock", f"remove --public-key '{fifth}'"))
        latest = hub.succeed("journalctl -u island-agent | grep -o 'roster version [0-9]* accepted' | tail -1 | grep -o '[0-9][0-9]*'").strip()
        member.succeed("systemctl kill -s CONT island-follow")
        member.wait_until_succeeds(f"journalctl -u island-follow | grep -q 'roster version {latest} accepted'", timeout=120)
        edge.wait_until_succeeds(f"journalctl -u island-coordinator | grep -q 'roster version {latest}'", timeout=120)
  '';

  silent = ''
    with subtest("with the edge silent, a rebooted hub keeps its members and they rekey with it directly"):
        edge.succeed("systemctl stop island-coordinator")
        hub.shutdown()
        hub.start()
        hub.wait_for_unit("island-agent.service")
        # On the fast clock the real time, which a machine begins with, is long past.
        ${lib.optionalString (
          clock != 1
        ) ''hub.succeed("date -s @" + edge.succeed("date +%s").strip())''}
        member.wait_until_succeeds("ping -c1 -W2 10.20.0.1", timeout=120)
        since = member.succeed("date +%s").strip()
        member.wait_until_succeeds(f"journalctl -u island-follow --since @{since} | grep -q 'paired with the hub'", timeout=120)
        retry(lambda _: agree(member, "${hubKey}", hub, member_key), timeout_seconds=60)
        member.succeed("ping -c1 -W2 10.20.0.1")
        edge.succeed("systemctl start island-coordinator")
        edge.wait_for_unit("island-coordinator.service")
        edge.wait_until_succeeds("ping -c1 -W2 10.20.0.1", timeout=420)
  '';

  stopped = ''
    with subtest("both services stop on SIGTERM within seconds"):
        hub.succeed("timeout 8 systemctl stop island-agent")
        edge.succeed("timeout 8 systemctl stop island-coordinator")
        hub.succeed("systemctl show -p Result --value island-agent | grep -qx success")
        edge.succeed("systemctl show -p Result --value island-coordinator | grep -qx success")
  '';

  test =
    name: clock: modules: parts:
    runTest {
      inherit name nodes;
      testScript = lib.concatStringsSep "\n" (
        [ (fast clock) ] ++ map (module: "import ${module}") modules ++ parts
      );
    };
in
{
  island-vm =
    test "island" clock
      [ "json" "shlex" "time" ]
      [
        start
        invited
        moved
        named
        keys
        rotated
      ];

  island-changes-vm =
    test "island-changes" clock
      [ "base64" "hashlib" "hmac" "json" "re" "shlex" ]
      [
        start
        joined
        keys
        invitations
        left
        silent
        stopped
      ];
}
// lib.optionalAttrs (clock == 1) {
  # The pause is eleven minutes, and what follows it is held to five seconds by the driver's clock.
  island-sleep-vm =
    test "island-sleep" 1
      [ "json" "shlex" "time" ]
      [
        start
        joined
        keys
        slept
      ];
}
