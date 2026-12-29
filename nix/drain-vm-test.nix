# The log drain, from a member's sealed lines to a real log store. Only the apps ship
# logs, so `trial-ship-logs` does it here as they do, with what home's directory says.
{
  module,
  pkgs,
  runTest,
  programs,
  trial-ship-logs,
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
    ;

  join = fixtures.joinWith "island";

  common = island: {
    imports = [ module ];
    networking.firewall.enable = false;
    environment.systemPackages = [
      pkgs.wireguard-tools
      pkgs.jq
      island
      trial-ship-logs
    ];
  };

  wireguard = address: privateKey: peer: {
    networking.wireguard.interfaces.island = {
      ips = [ "${address}/24" ];
      listenPort = 51820;
      privateKeyFile = toString (pkgs.writeText "island-key" privateKey);
      peers = [ (peer // { presharedKeyFile = linkKey; }) ];
    };
  };

  pool = {
    first = "10.20.0.10";
    last = "10.20.0.20";
  };
  edge = {
    address = "10.20.0.3";
    publicKey = edgeKey;
  };
in
{
  island-drain-vm = runTest {
    name = "island-drain";
    globalTimeout = 1200;

    nodes = {
      edge =
        { nodes, ... }:
        {
          imports = [
            (common programs.edge)
            (wireguard "10.20.0.3" fixtures.edgePrivate {
              publicKey = hubKey;
              allowedIPs = [ "10.20.0.1/32" ];
            })
          ];
          services.island.coordinator = {
            enable = true;
            package = programs.edge;
            hub = {
              address = "10.20.0.1";
              publicKey = hubKey;
            };
            inherit edge pool lockKeys;
            edgeHost = nodes.edge.networking.primaryIPAddress;
            dns = "10.20.0.1";
            enrolment.tls = false;
            hubPresharedKeyFile = linkKey;
          };
        };

      hub =
        { nodes, ... }:
        {
          imports = [
            (common programs.hub)
            (wireguard "10.20.0.1" fixtures.hubPrivate {
              publicKey = edgeKey;
              allowedIPs = [ "10.20.0.3/32" ];
              endpoint = "${nodes.edge.networking.primaryIPAddress}:51820";
              persistentKeepalive = 1;
            })
          ];
          services.island.agent = {
            enable = true;
            package = programs.hub;
            coordinator = "10.20.0.3";
            hubAddress = "10.20.0.1";
            rotateEvery = 10;
            publicAddressSources = [
              "file://${pkgs.writeText "address" nodes.hub.networking.primaryIPAddress}"
            ];
            edgePresharedKeyFile = linkKey;
            inherit edge pool lockKeys;
            machines = [ edge ];
            drain = {
              enable = true;
              url = "http://${nodes.hub.networking.primaryIPAddress}:8470";
              loki = "http://127.0.0.1:3100/loki/api/v1/push";
            };
          };

          # What stands before the drain, which itself listens on this machine alone.
          systemd.sockets.logs = {
            wantedBy = [ "sockets.target" ];
            listenStreams = [ "8470" ];
          };
          systemd.services.logs.serviceConfig.ExecStart =
            "${pkgs.systemd}/lib/systemd/systemd-socket-proxyd 127.0.0.1:7470";

          services.loki = {
            enable = true;
            configuration = {
              auth_enabled = false;
              server.http_listen_port = 3100;
              common = {
                path_prefix = "/var/lib/loki";
                replication_factor = 1;
                ring = {
                  instance_addr = "127.0.0.1";
                  kvstore.store = "inmemory";
                };
                storage.filesystem = {
                  chunks_directory = "/var/lib/loki/chunks";
                  rules_directory = "/var/lib/loki/rules";
                };
              };
              schema_config.configs = [
                {
                  from = "2024-01-01";
                  store = "tsdb";
                  object_store = "filesystem";
                  schema = "v13";
                  index = {
                    prefix = "index_";
                    period = "24h";
                  };
                }
              ];
            };
          };
        };

      member = common programs.member;
    };

    testScript = ''
      import json

      start_all()
      edge.wait_for_unit("island-coordinator.service", timeout=300)
      hub.wait_for_unit("island-agent.service", timeout=300)
      hub.wait_for_unit("island-drain.service", timeout=60)
      hub.wait_until_succeeds("curl -sf http://127.0.0.1:3100/ready", timeout=120)
      edge.wait_until_succeeds("journalctl -u island-coordinator | grep -q 'the hub moved'", timeout=60)

      with subtest("a member joins and pairs with the hub"):
          kem = edge.succeed("base64 -w0 /var/lib/island/enrolment-kem/kem.pub").strip()
          code = edge.succeed("island-coordinator invite | awk '/^code/ {print $2}'").strip()
          member.succeed("wg genkey > /root/key && chmod 600 /root/key")
          member.succeed(f"${join} /root/key member --edge-kem {kem} --code {code} > /root/membership.json")
          member.succeed("${fixtures.bring} /root/membership.json /root/key")
          member.succeed("mkdir -p /root/signing")
          for part in ["ed25519", "ml-dsa"]:
              value = hub.succeed(f"base64 -w0 /var/lib/island-agent/signing/{part}.pub").strip()
              member.succeed(f"echo {value} | base64 -d > /root/signing/{part}.pub")
          member.succeed("systemd-run --unit island-follow island follow --host 10.20.0.3 --port 7400 --interface island --hub-key ${hubKey} --edge-key ${edgeKey} --rotate-every 10 --hub-signing /root/signing --trust ${trustFile} --edge-base $(jq -r .edge.presharedKey /root/membership.json)")
          key = member.succeed("wg pubkey < /root/key").strip()
          address = member.succeed("jq -r .address /root/membership.json").strip()
          hub.succeed(f"echo yes | island roster --trust ${trustFile} --lock ${lockFiles} approve --public-key '{key}' --name member --address {address}")
          member.wait_until_succeeds("ping -c1 -W1 10.20.0.1", timeout=150)

      def stored():
          """What the log store has, by device."""
          out = hub.succeed("curl -sfG http://127.0.0.1:3100/loki/api/v1/query_range --data-urlencode 'query={job=\"island-devices\"}'")
          found = {}
          for stream in json.loads(out)["data"]["result"]:
              found.setdefault(stream["stream"]["device"], []).extend(line for _, line in stream["values"])
          return found

      with subtest("a member's lines reach the log store under its name, and nobody else's do"):
          line = member.succeed("date -u +%Y-%m-%dT%H:%M:%SZ").strip() + " tunnel follow: the tunnel is up"
          member.wait_until_succeeds(f"trial-ship-logs 10.20.0.1 /root/key '{line}'", timeout=60)
          retry(lambda _: stored() == {"member": [line]}, timeout_seconds=60)
          # The tunnel says who asks for the directory, and the seal whose lines they are.
          member.succeed("wg genkey > /root/other")
          refused = member.fail(f"trial-ship-logs 10.20.0.1 /root/other '{line} again' 2>&1")
          assert "the batch does not open" in refused, refused
          assert stored() == {"member": [line]}, stored()

      with subtest("the drain runs with no right but its own keys"):
          hub.succeed("systemctl show -p User --value island-drain | grep -qv root")
          hub.succeed("[ \"$(stat -Lc %a /var/lib/island-drain/kem.key)\" = 600 ] && [ \"$(stat -Lc %a /var/lib/island-drain/kem.pub)\" = 644 ]")

      with subtest("a log store that is away is told to the member, whose lines are not lost"):
          hub.succeed("systemctl stop loki")
          refused = member.fail(f"trial-ship-logs 10.20.0.1 /root/key '{line} later' 2>&1")
          assert "the log store did not take the batch" in refused, refused
          hub.succeed("systemctl start loki")
          hub.wait_until_succeeds("curl -sf http://127.0.0.1:3100/ready", timeout=120)
          member.succeed(f"trial-ship-logs 10.20.0.1 /root/key '{line} later'")
          retry(lambda _: f"{line} later" in stored()["member"], timeout_seconds=60)
    '';
  };
}
