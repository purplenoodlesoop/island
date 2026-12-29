{
  appId,
  bundles,
  pkgs,
  runTest,
  ...
}:
let
  fixtures = import ./test-fixtures.nix { inherit pkgs; };
  inherit (fixtures)
    hubKey
    edgeKey
    linkKey
    lockFiles
    trustFile
    bring
    ;

  join = fixtures.joinWith "/root/island";
  copied = "cp ${bundles}/* /root/ && chmod 755 /root/island*";
  # The unit runs this file, with nothing of the machine's Nix store in it.
  alone =
    unit: path:
    "pid=$(systemctl show -p MainPID --value ${unit}) && [ $(readlink /proc/$pid/exe) = ${path} ] && ! grep -q /nix/store /proc/$pid/maps";
  wg = "${pkgs.wireguard-tools}/bin/wg";

  edgeSecret = pkgs.writeText "island-edge-key" fixtures.edgePrivate;
  hubSecret = pkgs.writeText "island-hub-key" fixtures.hubPrivate;

  plain = {
    networking.firewall.enable = false;
  };

  member = {
    networking.firewall.enable = false;
    environment.systemPackages = [
      pkgs.wireguard-tools
      pkgs.jq
    ];
  };
in
{
  island-bundle-vm = runTest {
    name = "island-bundle";

    nodes = {
      edge = plain;
      hub = plain;
      inherit member;
    };

    testScript =
      { nodes, ... }:
      let
        edgeIp = nodes.edge.networking.primaryIPAddress;
      in
      ''
        start_all()
        edge.wait_for_unit("multi-user.target")
        hub.wait_for_unit("multi-user.target")
        for machine in [edge, hub, member]:
            machine.succeed("${copied}")
            machine.succeed("! command -v island && ! command -v island-agent && ! command -v island-coordinator")

        with subtest("install brings up the coordinator and its interface from the bundle, without the module"):
            edge.succeed("mkdir -p /etc/island && cp ${linkKey} /etc/island/link.psk && cp ${edgeSecret} /etc/island/coordinator.key && chmod 600 /etc/island/*")
            edge.succeed(
                "/root/island-coordinator install"
                " --hub-address 10.20.0.1 --hub-key ${hubKey}"
                " --edge-address 10.20.0.3 --edge-key ${edgeKey} --edge-host ${edgeIp}"
                " --pool-first 10.20.0.10 --pool-last 10.20.0.20 --dns 10.20.0.1 --no-tls"
                " --hub-psk-file /etc/island/link.psk --lock-key ${lockFiles}"
                " --tunnel-address 10.20.0.3/24"
                " --peer key=${hubKey},allowed=10.20.0.1/32,psk=/etc/island/link.psk --runtime < /dev/null"
            )
            edge.wait_for_unit("island-coordinator.service")
            edge.wait_until_succeeds("[ \"$(${wg} show island public-key)\" = '${edgeKey}' ]", timeout=30)
            edge.succeed("${wg} show island allowed-ips | grep -F '${hubKey}' | grep -q '10.20.0.1/32'")
            edge.succeed("systemctl show -p ProtectSystem --value island-coordinator | grep -qx strict")
            edge.succeed("systemctl show -p NoNewPrivileges --value island-coordinator | grep -qx yes")
            edge.succeed("systemctl show -p LimitCORE --value island-coordinator | grep -qx 0")
            edge.succeed("[ \"$(stat -c %a /var/lib/island)\" = 700 ] && [ \"$(stat -c %a /etc/island/coordinator.json)\" = 600 ]")
            edge.wait_for_file("/var/lib/island/enrolment-kem/kem.pub")
            edge.succeed("cmp /root/island-coordinator /usr/local/bin/island-coordinator")
            edge.succeed("${alone "island-coordinator" "/usr/local/bin/island-coordinator"}")

        with subtest("install says what is missing"):
            out = edge.fail("/root/island-coordinator install --hub-address 10.20.0.1 < /dev/null 2>&1")
            assert "--pool-first is needed" in out, out

        with subtest("install brings up the agent, which dials the edge"):
            hub.succeed("mkdir -p /etc/island /run/island-test && cp ${linkKey} /etc/island/link.psk && cp ${hubSecret} /etc/island/agent.key && chmod 600 /etc/island/*")
            hub.succeed("ip -4 -o addr show eth1 | awk '{print $4}' | cut -d/ -f1 > /run/island-test/address")
            hub.succeed(
                "/root/island-agent install"
                " --coordinator 10.20.0.3 --hub-address 10.20.0.1"
                " --edge-address 10.20.0.3 --edge-key ${edgeKey}"
                " --pool-first 10.20.0.10 --pool-last 10.20.0.20 --rotate-every 10"
                " --public-address-source file:///run/island-test/address"
                " --edge-psk-file /etc/island/link.psk --lock-key ${lockFiles} --machine 10.20.0.3=${edgeKey}"
                " --tunnel-address 10.20.0.1/24"
                " --peer key=${edgeKey},allowed=10.20.0.3/32,endpoint=${edgeIp}:51820,psk=/etc/island/link.psk,keepalive=1 --runtime < /dev/null"
            )
            hub.wait_for_unit("island-agent.service")
            hub.wait_until_succeeds("ping -c1 -W1 10.20.0.3", timeout=60)
            edge.wait_until_succeeds("journalctl -u island-coordinator | grep -q 'the hub moved'", timeout=60)
            hub.wait_for_file("/var/lib/island-agent/signing/ml-dsa.pub")
            hub.wait_until_succeeds("[ \"$(stat -c %a /var/lib/island-names)\" = 755 ]", timeout=30)
            hub.succeed("[ \"$(stat -c %a /var/lib/island-agent)\" = 700 ] && [ \"$(stat -c %a /etc/island/agent.json)\" = 600 ]")
            hub.succeed("systemctl show -p MemoryMax --value island-agent | grep -qx 536870912")
            hub.succeed("cmp /root/island-agent /usr/local/bin/island-agent")
            hub.succeed("${alone "island-agent" "/usr/local/bin/island-agent"}")

        with subtest("a member enrols with the bundled CLI, is approved and reaches the hub"):
            kem = edge.succeed("base64 -w0 /var/lib/island/enrolment-kem/kem.pub").strip()
            code = edge.succeed("/usr/local/bin/island-coordinator invite | awk '/^code/ {print $2}'").strip()
            member.succeed("wg genkey > /root/key && chmod 600 /root/key")
            member.succeed(f"${join} /root/key member --edge-kem {kem} --code {code} > /root/membership.json")
            member.succeed("${bring} /root/membership.json /root/key")
            member.wait_until_succeeds("ping -c1 -W1 10.20.0.3", timeout=60)
            signing = {part: hub.succeed(f"base64 -w0 /var/lib/island-agent/signing/{part}.pub").strip() for part in ["ed25519", "ml-dsa"]}
            member.succeed("mkdir -p /root/signing")
            for part, value in signing.items():
                member.succeed(f"echo {value} | base64 -d > /root/signing/{part}.pub")
            member.succeed("systemd-run --unit island-follow /root/island follow --host 10.20.0.3 --port 7400 --interface island --hub-key ${hubKey} --edge-key ${edgeKey} --rotate-every 10 --hub-signing /root/signing --trust ${trustFile} --edge-base $(jq -r .edge.presharedKey /root/membership.json)")
            key = member.succeed("wg pubkey < /root/key").strip()
            address = member.succeed("jq -r .address /root/membership.json").strip()
            hub.succeed(f"echo yes | /root/island roster --trust ${trustFile} --lock ${lockFiles} approve --public-key '{key}' --name member --address {address}")
            hub.wait_until_succeeds(f"${wg} show island peers | grep -qF '{key}'", timeout=30)
            member.wait_until_succeeds("ping -c1 -W1 10.20.0.1", timeout=150)
            member.wait_until_succeeds("journalctl -u island-follow | grep -q 'paired with the hub'", timeout=90)
            hub.wait_until_succeeds("grep -q ' member.island$' /var/lib/island-names/members", timeout=30)
            member.succeed("${alone "island-follow" "/root/island"}")

        with subtest("the bundled tunnel helper installs itself and serves the group island alone"):
            member.succeed("useradd -m dana && useradd -m erin && install -D -m 755 /root/island-linux /opt/island/island-linux")
            member.succeed("SUDO_USER=dana /root/island tunneld install --runtime < /dev/null")
            member.wait_for_unit("island-tunnel.service")
            member.wait_for_file("/run/island/tunnel.sock")
            member.succeed("[ \"$(stat -c '%a %U %G' /run/island/tunnel.sock)\" = '660 root island' ]")
            member.succeed("id -nG dana | grep -qw island")
            member.succeed("systemctl show -p ProtectSystem --value island-tunnel | grep -qx strict")
            member.succeed("systemctl show -p CapabilityBoundingSet --value island-tunnel | grep -qx cap_net_admin")
            member.succeed("grep -q auth_self /usr/share/polkit-1/actions/dev.island.sign.policy")
            member.succeed("echo '{\"call\":\"kemKeyPair\"}' | runuser -u dana -- /usr/local/bin/island tunneld call | grep -q '\"reply\":\"kemKeyPair\"'")
            member.succeed("echo '{\"call\":\"keyPair\"}' | runuser -u dana -- /opt/island/island-linux tunneld call | grep -q '\"reply\":\"keyPair\"'")
            member.fail("echo '{\"call\":\"keyPair\"}' | runuser -u erin -- /usr/local/bin/island tunneld call")
            member.succeed("${alone "island-tunnel" "/usr/local/bin/island"}")
            member.succeed("runuser -u dana -- /opt/island/island-linux desktop && grep -qx 'Exec=\"/opt/island/island-linux\"' /home/dana/.local/share/applications/${appId}.desktop")

        with subtest("the services stop on SIGTERM within seconds and start again"):
            hub.succeed("timeout 8 systemctl stop island-agent")
            edge.succeed("timeout 8 systemctl stop island-coordinator")
            hub.succeed("systemctl show -p Result --value island-agent | grep -qx success")
            edge.succeed("systemctl show -p Result --value island-coordinator | grep -qx success")
            edge.succeed("systemctl start island-coordinator")
            hub.succeed("systemctl start island-agent")
            edge.wait_for_unit("island-coordinator.service")
            hub.wait_for_unit("island-agent.service")
            # The pair may be in the middle of a new key when home starts again.
            member.wait_until_succeeds("ping -c1 -W2 10.20.0.1", timeout=60)
      '';
  };
}
