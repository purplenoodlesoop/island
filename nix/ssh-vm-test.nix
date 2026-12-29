{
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
    hubPrivate
    edgePrivate
    ;

  join = fixtures.joinWith "island";

  builderPrivate = "MMU7SGVy+qsSkTrbajNp32ZqtcF3c1vUG06k4Fik038=";
  builderKey = "VP+pg0wkMLZpMtY6QedzJET/2I6+hc6sNZMDgIdd1jI=";
  builderLink = toString (
    pkgs.writeText "island-builder-psk" "CwiFBZYYBrpEkbg+y57uF2+NAnEz9j2qPQRpnNs4+7k="
  );

  common = island: {
    imports = [ module ];
    networking.firewall.enable = false;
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

  certified = island: users: {
    services.island.ssh = {
      enable = true;
      package = island;
      hub = "10.20.0.1";
      inherit users;
    };
  };
in
{
  island-ssh-vm = runTest {
    name = "island-ssh";
    globalTimeout = 1200;

    nodes = {
      edge =
        { nodes, ... }:
        {
          imports = [
            (common programs.edge)
            (wireguard "10.20.0.3" edgePrivate [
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
            machines = [
              {
                address = "10.20.0.2";
                publicKey = builderKey;
              }
            ];
            pool = {
              first = "10.20.0.10";
              last = "10.20.0.20";
            };
            dns = "10.20.0.1";
            enrolment.tls = false;
            hubPresharedKeyFile = linkKey;
            inherit lockKeys;
          };
        };

      hub =
        { nodes, ... }:
        {
          imports = [
            (common programs.hub)
            (wireguard "10.20.0.1" hubPrivate [
              {
                publicKey = edgeKey;
                presharedKeyFile = linkKey;
                allowedIPs = [ "10.20.0.3/32" ];
                endpoint = "${nodes.edge.networking.primaryIPAddress}:51820";
                persistentKeepalive = 1;
              }
              {
                publicKey = builderKey;
                presharedKeyFile = builderLink;
                allowedIPs = [ "10.20.0.2/32" ];
              }
            ])
            (certified programs.hub [ "root" ])
          ];
          boot.kernel.sysctl."net.ipv4.ip_forward" = 1;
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
              {
                address = "10.20.0.2";
                publicKey = builderKey;
                name = "builder";
              }
            ];
            name = "gateway";
          };
        };

      builder =
        { nodes, ... }:
        {
          imports = [
            (common programs.member)
            (wireguard "10.20.0.2" builderPrivate [
              {
                publicKey = hubKey;
                presharedKeyFile = builderLink;
                allowedIPs = [ "10.20.0.0/24" ];
                endpoint = "${nodes.hub.networking.primaryIPAddress}:51820";
                persistentKeepalive = 1;
              }
            ])
            (certified programs.member [ ])
          ];
          users.users.alice.isNormalUser = true;
          users.users.builds.isNormalUser = true;
          services.openssh = {
            enable = true;
            settings.PasswordAuthentication = false;
          };
          services.island.ssh.access = {
            alice = [ { principal = "member"; } ];
            builds = [
              {
                principal = "gateway";
                command = "echo restricted";
              }
            ];
          };
        };

      member = {
        imports = [
          (common programs.member)
          (certified programs.member [ "alice" ])
        ];
        users.users.alice.isNormalUser = true;
      };

      stranded = {
        imports = [
          (common programs.member)
          (certified programs.member [ ])
        ];
        users.users.alice.isNormalUser = true;
        services.openssh = {
          enable = true;
          settings.PasswordAuthentication = false;
          authorizedKeysFiles = lib.mkOverride 10 [ "%h/.ssh/authorized_keys" ];
        };
        services.island.ssh.access.alice = [ { principal = "member"; } ];
      };
    };

    testScript = ''
      import json
      import shlex
      import time

      import datetime

      def bounded(method):
          def call(*commands, timeout=datetime.timedelta(seconds=120)):
              return method(*commands, timeout=timeout)
          return call

      for machine in [edge, hub, builder, member, stranded]:
          machine.succeed = bounded(machine.succeed)
          machine.fail = bounded(machine.fail)

      start_all()
      edge.wait_for_unit("island-coordinator.service", timeout=300)
      hub.wait_for_unit("island-agent.service", timeout=300)
      edge.wait_until_succeeds("journalctl -u island-coordinator | grep -q 'the hub moved'", timeout=60)
      hub.succeed("cp -r ${lockFiles} /root/lock && chmod -R u+w /root/lock")
      hub.succeed("mkdir -p /run/island-test && ip -4 -o addr show eth1 | awk '{print $4}' | cut -d/ -f1 > /run/island-test/address")
      kem = edge.succeed("base64 -w0 /var/lib/island/enrolment-kem/kem.pub").strip()
      hub.wait_for_file("/var/lib/island-agent/signing/ml-dsa.pub", timeout=120)
      signing = {part: hub.succeed(f"base64 -w0 /var/lib/island-agent/signing/{part}.pub").strip() for part in ["ed25519", "ml-dsa"]}

      def roster(change):
          return f"echo yes | island roster --trust ${trustFile} --lock /root/lock {change}"

      code = edge.succeed("island-coordinator invite | awk '/^code/ {print $2}'").strip()
      member.succeed("wg genkey > /root/key && chmod 600 /root/key")
      member.succeed(f"${join} /root/key member --edge-kem {kem} --code {code} > /root/membership.json")
      member.succeed("${bring} /root/membership.json /root/key")
      member.succeed("mkdir -p /root/signing")
      for part, value in signing.items():
          member.succeed(f"echo {value} | base64 -d > /root/signing/{part}.pub")
      member.succeed("systemd-run --unit island-follow --setenv=PATH=/run/current-system/sw/bin island follow --host 10.20.0.3 --port 7400 --interface island --hub-key ${hubKey} --edge-key ${edgeKey} --rotate-every 10 --hub-signing /root/signing --trust ${trustFile} --edge-base $(jq -r .edge.presharedKey /root/membership.json)")
      member_key = member.succeed("wg pubkey < /root/key").strip()
      member_address = member.succeed("jq -r .address /root/membership.json").strip()
      hub.succeed(roster(f"approve --public-key '{member_key}' --name Member --address {member_address}"))
      member.wait_until_succeeds("ping -c1 -W1 10.20.0.1", timeout=150)
      member.wait_until_succeeds("ping -c1 -W1 10.20.0.2", timeout=60)

      state = "/var/lib/island-ssh"
      alice = f"{state}/users/alice/id_ed25519"
      plain = ["-n", "-F", "none", "-o", "ConnectTimeout=10", "-o", "ServerAliveInterval=5", "-o", "BatchMode=yes", "-o", "StrictHostKeyChecking=no", "-o", "UserKnownHostsFile=/dev/null", "-o", "IdentitiesOnly=yes"]

      with subtest("a machine that cannot reach the hub at boot still runs sshd and takes its transition key"):
          stranded.wait_for_unit("sshd.service", timeout=300)
          stranded.succeed("systemctl show -p Result --value island-ssh-revocations | grep -qx success")
          stranded.succeed(f"ssh-keygen -Q -l -f {state}/revoked.krl")
          stranded.fail(f"test -e {state}/host-cert.pub")
          stranded.succeed("ssh-keygen -q -t ed25519 -N ''' -f /root/transition && install -d -o alice -m 700 /home/alice/.ssh && install -o alice -m 600 /root/transition.pub /home/alice/.ssh/authorized_keys")
          stranded.succeed("ssh " + " ".join(plain) + " -i /root/transition alice@127.0.0.1 true")
          stranded.wait_until_succeeds("journalctl -u island-ssh | grep -q 'the hub does not tell what is revoked'", timeout=60)
          kept = stranded.succeed(f"sha256sum {state}/revoked.krl")
          stranded.succeed("systemctl restart island-ssh-revocations")
          assert stranded.succeed(f"sha256sum {state}/revoked.krl") == kept

      with subtest("the hub makes the authority and keeps it to itself; a machine takes its host certificate from it"):
          hub.wait_for_file("/var/lib/island-agent/ssh/ca.pub", timeout=120)
          hub.succeed("[ \"$(stat -c %a /var/lib/island-agent/ssh)\" = 700 ] && [ \"$(stat -c %a /var/lib/island-agent/ssh/ca)\" = 600 ]")
          authority = hub.succeed("cut -d' ' -f1,2 /var/lib/island-agent/ssh/ca.pub").strip()
          builder.wait_until_succeeds(f"[ \"$(cut -d' ' -f1,2 {state}/authority.pub)\" = '{authority}' ]", timeout=60)
          builder.wait_until_succeeds(f"ssh-keygen -L -f {state}/host-cert.pub | grep -q 'host certificate'", timeout=60)
          principals = builder.succeed(f"ssh-keygen -L -f {state}/host-cert.pub | sed -n '/Principals:/,/Critical/p'")
          for name in ["builder", "builder.island", "10.20.0.2"]:
              assert name in principals, principals
          builder.wait_until_succeeds("journalctl -u sshd | grep -q 'Received SIGHUP'", timeout=60)

      with subtest("a member logs in by its roster name, and the host's certificate leaves nothing to confirm"):
          member.wait_until_succeeds(f"ssh-keygen -L -f {alice}-cert.pub | sed -n '/Principals:/,/Critical/p' | grep -qx '\\s*member'", timeout=60)
          member.succeed(f"[ \"$(stat -c '%U %a' {alice})\" = 'alice 600' ]")
          member.wait_until_succeeds("runuser -u alice -- ssh -n -o ConnectTimeout=10 -o ServerAliveInterval=5 -o BatchMode=yes -o StrictHostKeyChecking=yes alice@10.20.0.2 whoami | grep -qx alice", timeout=60)
          member.fail("runuser -u alice -- ssh -n -o ConnectTimeout=10 -o ServerAliveInterval=5 -o BatchMode=yes -o StrictHostKeyChecking=yes builds@10.20.0.2 true")

      with subtest("a machine's principal with a forced command runs that command alone"):
          hub.wait_until_succeeds(f"ssh-keygen -L -f {state}/users/root/id_ed25519-cert.pub | grep -q 'gateway'", timeout=60)
          out = hub.succeed("ssh -n -o ConnectTimeout=10 -o ServerAliveInterval=5 -o BatchMode=yes -o StrictHostKeyChecking=yes builds@10.20.0.2 'touch /tmp/escaped; id'")
          assert out.strip() == "restricted", out
          builder.fail("test -e /tmp/escaped")
          hub.fail("ssh -n -o ConnectTimeout=10 -o ServerAliveInterval=5 -o BatchMode=yes -o StrictHostKeyChecking=yes alice@10.20.0.2 true")

      with subtest("a key without a certificate is refused, even one in authorized_keys"):
          member.succeed("runuser -u alice -- ssh-keygen -q -t ed25519 -N ''' -f /home/alice/plain")
          bare = member.succeed("cat /home/alice/plain.pub").strip()
          builder.succeed(f"install -d -o alice -m 700 /home/alice/.ssh && echo '{bare}' > /home/alice/.ssh/authorized_keys && chown alice /home/alice/.ssh/authorized_keys && chmod 600 /home/alice/.ssh/authorized_keys")
          member.fail("runuser -u alice -- ssh " + " ".join(plain) + " -i /home/alice/plain alice@10.20.0.2 true")

      with subtest("a stranger to the hub gets no certificate"):
          edge.fail(
              "${pkgs.grpcurl}/bin/grpcurl -plaintext -max-time 10 -import-path ${protocol.proto} -proto island/v1/island.proto"
              " -d '{\"publicKey\": \"" + bare + "\", \"kind\": \"CERTIFICATE_KIND_USER\"}' 10.20.0.1:740 island.v1.Hub/Certify"
          )

      def certify(key, kind, to="10.20.0.1:740"):
          body = json.dumps({"publicKey": key, "kind": kind})
          return "${pkgs.grpcurl}/bin/grpcurl -plaintext -max-time 10 -import-path ${protocol.proto} -proto island/v1/island.proto -d " + shlex.quote(body) + " " + to + " island.v1.Hub/Certify"

      with subtest("only root on a machine speaks for the machine; a member's device is the member"):
          host = builder.succeed("cat /etc/ssh/ssh_host_ed25519_key.pub").strip()
          builder.fail("runuser -u alice -- " + certify(host, "CERTIFICATE_KIND_HOST"))
          builder.fail("runuser -u alice -- " + certify(host, "CERTIFICATE_KIND_USER"))
          builder.fail("runuser -u alice -- ${pkgs.socat}/bin/socat -T1 STDIO TCP:10.20.0.1:740,sourceport=1001 < /dev/null")
          builder.succeed("systemd-run --unit privileged-hub ${pkgs.socat}/bin/socat TCP-LISTEN:7740,bind=127.0.0.1,reuseaddr,fork TCP:10.20.0.1:740,sourceport=1000,reuseaddr")
          builder.wait_for_open_port(7740, timeout=60)
          answer = json.loads(builder.succeed(certify(host, "CERTIFICATE_KIND_HOST", to="127.0.0.1:7740")))
          assert answer["certificate"].startswith("ssh-ed25519-cert-v01@openssh.com "), answer
          member.succeed("runuser -u alice -- " + certify(bare, "CERTIFICATE_KIND_USER"))
          member.fail("runuser -u alice -- " + certify(bare, "CERTIFICATE_KIND_HOST"))

      with subtest("a member the roster removes is refused at once, wherever its certificate goes"):
          builder.succeed("install -d -m 700 /root/carried")
          for suffix in ["", "-cert.pub"]:
              carried = member.succeed(f"base64 -w0 {alice}{suffix}").strip()
              builder.succeed(f"echo {carried} | base64 -d > /root/carried/id_ed25519{suffix} && chmod 600 /root/carried/id_ed25519{suffix}")
          carry = " ".join(plain) + " -i /root/carried/id_ed25519 -o CertificateFile=/root/carried/id_ed25519-cert.pub alice@127.0.0.1"
          builder.succeed(f"ssh {carry} true")
          removed = time.monotonic()
          hub.succeed(roster(f"remove --public-key '{member_key}'"))
          builder.wait_until_succeeds(f"(ssh-keygen -Q -f {state}/revoked.krl /root/carried/id_ed25519-cert.pub || true) | grep -q REVOKED", timeout=10)
          builder.fail(f"ssh {carry} true")
          assert time.monotonic() - removed < 15
          builder.succeed("journalctl -u sshd | grep -q 'revoked'")
          builder.succeed(f"ssh-keygen -Q -f {state}/revoked.krl {state}/host-cert.pub | grep -q ok")
          hub.succeed("ssh -n -o ConnectTimeout=10 -o ServerAliveInterval=5 -o BatchMode=yes -o StrictHostKeyChecking=yes builds@10.20.0.2 true")
    '';
  };
}
