import "dart:convert";

import "package:fast_immutable_collections/fast_immutable_collections.dart";
import "package:fixnum/fixnum.dart";
import "package:flutter_test/flutter_test.dart";
import "package:island/gen/island/v1/island.pb.dart";
import "package:island/ssh/model/termux.dart";
import "package:island/ssh/termux_access.dart";

const _key = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIOnly island";

final class _Fake {
  _Fake(this.answers);

  final List<Map<Object?, Object?>> answers;
  final runs = <IList<String>>[];
  final certified = <String>[];

  Future<Map<Object?, Object?>> run(IList<String> arguments) async {
    runs.add(arguments);
    return answers[runs.length - 1];
  }

  TermuxAccess get access => TermuxAccess(
    run: run,
    revoked: () async => RevokedResponse(
      krl: [1, 2, 3],
      authority: "ssh-ed25519 AAAAauthority",
      hosts: ["server", "server.island", "10.20.0.2"],
    ),
    certify: (publicKey) async {
      certified.add(publicKey);
      return CertifyResponse(
        certificate: "ssh-ed25519-cert-v01@openssh.com AAAAcert",
        validAfter: Int64(1000),
        validBefore: Int64(3000),
      );
    },
  );
}

String _decoded(String argument) => utf8.decode(base64Decode(argument));

void main() {
  test("Termux's answers read as what is missing or what ran", () {
    expect(
      TermuxOutcome.of(const {"missing": "termux"}),
      const TermuxOutcome.missing(TermuxMissing.termux),
    );
    expect(
      TermuxOutcome.of(const {"missing": "permission"}),
      const TermuxOutcome.missing(TermuxMissing.permission),
    );
    expect(
      TermuxOutcome.of(const {"missing": "answer"}),
      const TermuxOutcome.missing(TermuxMissing.answer),
    );
    expect(
      TermuxOutcome.of(const {
        "err": 2,
        "errmsg": "Visit allow-external-apps in termux.properties",
      }),
      const TermuxOutcome.missing(TermuxMissing.externalApps),
    );
    expect(
      TermuxOutcome.of(const {"err": -1, "exitCode": 3}),
      const TermuxOutcome.missing(TermuxMissing.openssh),
    );
    expect(
      TermuxOutcome.of(const {"err": 5, "errmsg": "broken"}),
      const TermuxOutcome.failed("broken"),
    );
    expect(
      TermuxOutcome.of(const {"err": -1, "exitCode": 1, "stderr": "no"}),
      const TermuxOutcome.failed("no"),
    );
    expect(
      TermuxOutcome.of(const {"err": -1, "exitCode": 0, "stdout": _key}),
      const TermuxOutcome.ran(_key),
    );
  });

  test("a certificate is renewed from half its life, or once revoked", () {
    final now = DateTime.fromMillisecondsSinceEpoch(2000 * 1000);
    expect(TermuxKey.parse("$_key\n")!.due(now), isTrue);
    expect(TermuxKey.parse("$_key\n2001\nheld\n")!.due(now), isFalse);
    expect(TermuxKey.parse("$_key\n2000\nheld\n")!.due(now), isTrue);
    expect(TermuxKey.parse("$_key\n9999\nrevoked\n")!.due(now), isTrue);
    expect(TermuxKey.parse("bash: ssh-keygen: not found"), isNull);
    expect(TermuxScript.renewAfterOf(1000, 3000), 2000);
  });

  test("a fresh key is certified as the member and installed whole", () async {
    final fake = _Fake([
      const {"err": -1, "exitCode": 0, "stdout": "$_key\n"},
      const {"err": -1, "exitCode": 0, "stdout": ""},
    ]);
    final kept = await fake.access.keep(DateTime.now());
    expect(kept.missing, isNull);
    expect(fake.certified, [_key]);
    final install = fake.runs[1];
    expect(install.sublist(0, 1).unlock, ["-c"]);
    expect(base64Decode(install[3]), [1, 2, 3]);
    expect(
      _decoded(install[4]),
      "@cert-authority server,server.island,10.20.0.2 "
      "ssh-ed25519 AAAAauthority\n",
    );
    expect(_decoded(install[5]), "ssh-ed25519-cert-v01@openssh.com AAAAcert\n");
    expect(_decoded(install[6]), "2000\n");
    expect(_decoded(install[7]).split("\n").first, startsWith("Match host "));
    expect(
      _decoded(install[7]),
      contains("Host server server.island\n  HostName 10.20.0.2\n"),
    );
  });

  test("a certificate not yet due only refreshes the lists", () async {
    final fake = _Fake([
      const {"err": -1, "exitCode": 0, "stdout": "$_key\n9999999999\nheld"},
      const {"err": -1, "exitCode": 0, "stdout": ""},
    ]);
    await fake.access.keep(DateTime.now());
    expect(fake.certified, isEmpty);
    expect(fake.runs[1][5], "");
    expect(fake.runs[1][6], "");
  });

  test("with Termux missing nothing reaches the hub", () async {
    final fake = _Fake([
      const {"missing": "permission"},
    ]);
    final kept = await fake.access.keep(DateTime.now());
    expect(kept.missing, TermuxMissing.permission);
    expect(fake.runs, hasLength(1));
    expect(fake.certified, isEmpty);
  });
}
