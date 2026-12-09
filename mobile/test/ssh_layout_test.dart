import "package:flutter_test/flutter_test.dart";
import "package:island/ssh/model/ssh_layout.dart";

void main() {
  const layout = SshLayout("/Users/owner");

  test("a sandboxed app finds the owner's own home", () {
    expect(
      SshLayout.of(
        "/Users/owner/Library/Containers/org.purplenoodlesoop.island/Data",
      ).directory,
      "/Users/owner/.ssh/island",
    );
  });

  test("the Include goes first, once", () {
    const existing = "Host server\n  User owner\n";
    final once = layout.included(existing);
    expect(once.split("\n").first, SshLayout.include);
    expect(once.endsWith(existing), isTrue);
    expect(layout.included(once), once);
  });

  test("the configuration applies to island hosts alone and ends open", () {
    final config = layout.clientConfig([
      "server",
      "server.island",
      "10.20.0.2",
    ]);
    final lines = config.trim().split("\n");
    expect(lines.first, "Match host server,server.island,10.20.0.2");
    expect(lines.last, "Match all");
    expect(layout.clientConfig([]), "");
  });

  test("each machine's names lead ssh to its address", () {
    expect(
      layout.clientConfig([
        "server",
        "server.island",
        "10.20.0.2",
        "home",
        "home.island",
        "10.20.0.1",
      ]),
      "Match host server,server.island,10.20.0.2,home,home.island,10.20.0.1\n"
      "  IdentityFile ~/.ssh/island/id_ed25519\n"
      "  CertificateFile ~/.ssh/island/id_ed25519-cert.pub\n"
      "  UserKnownHostsFile ~/.ssh/known_hosts ~/.ssh/island/known_hosts\n"
      "  RevokedHostKeys ~/.ssh/island/revoked.krl\n"
      "Host server server.island\n"
      "  HostName 10.20.0.2\n"
      "Host home home.island\n"
      "  HostName 10.20.0.1\n"
      "Match all\n",
    );
  });

  test("names without an address after them get no HostName", () {
    expect(
      layout
          .machines(["10.20.0.9", "edge", "fd00::1", "stray"])
          .map((machine) => "${machine.$1.join(" ")} -> ${machine.$2}"),
      ["edge -> fd00::1"],
    );
    expect(layout.machines([]), isEmpty);
  });
}
