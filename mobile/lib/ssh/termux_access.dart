import "package:fast_immutable_collections/fast_immutable_collections.dart";
import "package:island/gen/island/v1/island.pb.dart";
import "package:island/island/edge.dart";
import "package:island/island/model/deployment.dart";
import "package:island/ssh/model/ssh_layout.dart";
import "package:island/ssh/model/termux.dart";
import "package:island_tunnel/island_tunnel.dart";

final class TermuxAccess {
  const TermuxAccess({
    required this.run,
    required this.revoked,
    required this.certify,
  });

  static const layout = SshLayout("/data/data/com.termux/files/home");

  final Future<Map<Object?, Object?>> Function(IList<String> arguments) run;
  final Future<RevokedResponse> Function() revoked;
  final Future<CertifyResponse> Function(String publicKey) certify;

  factory TermuxAccess.through(IslandTunnel tunnel, Deployment at) =>
      TermuxAccess(
        run: (arguments) => tunnel.termux(arguments.unlock),
        revoked: () => Edge.revoked(at),
        certify: (publicKey) => Edge.certify(at, publicKey),
      );

  static DateTime _until(CertifyResponse answer) =>
      DateTime.fromMillisecondsSinceEpoch(answer.validBefore.toInt() * 1000);

  Future<({TermuxMissing? missing, String? line, DateTime? renewAt})> keep(
    DateTime now,
  ) async {
    switch (TermuxOutcome.of(await run(TermuxScript.keyed()))) {
      case TermuxAbsent(:final what):
        return (missing: what, line: null, renewAt: null);
      case TermuxFailed(:final reason):
        throw StateError("Termux could not make the SSH key: $reason");
      case TermuxRan(:final stdout):
        final key = TermuxKey.parse(stdout);
        if (key == null) {
          throw StateError("Termux answered without a public key");
        }
        final listed = await revoked();
        final hosts = listed.hosts.where(layout.safeHost).toList();
        final answer = key.due(now) ? await certify(key.publicKey) : null;
        final renewed = answer == null
            ? null
            : TermuxScript.renewAfterOf(
                answer.validAfter.toInt(),
                answer.validBefore.toInt(),
              );
        final renewAt = switch (renewed ?? key.renewAfter) {
          final int seconds => DateTime.fromMillisecondsSinceEpoch(
            seconds * 1000,
          ),
          null => null,
        };
        final installed = TermuxOutcome.of(
          await run(
            TermuxScript.install(
              revoked: listed.krl,
              knownHosts: layout.knownHostsLine(hosts, listed.authority),
              config: layout.clientConfig(hosts),
              certificate: answer?.certificate,
              renewAfter: renewed,
            ),
          ),
        );
        return switch (installed) {
          TermuxAbsent(:final what) => (
            missing: what,
            line: null,
            renewAt: null,
          ),
          TermuxFailed(:final reason) => throw StateError(
            "Termux could not keep the SSH files: $reason",
          ),
          TermuxRan() when answer != null => (
            missing: null,
            line: "SSH certificate in Termux renewed until ${_until(answer)}",
            renewAt: renewAt,
          ),
          TermuxRan() => (missing: null, line: null, renewAt: renewAt),
        };
    }
  }
}
