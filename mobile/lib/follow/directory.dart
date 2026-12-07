import "dart:convert";
import "dart:typed_data";

import "package:fixnum/fixnum.dart";
import "package:island/gen/island/v1/island.pb.dart";
import "package:island/island/model/deployment.dart";
import "package:island/island/model/ladder.dart";
import "package:island/island/model/plan.dart";
import "package:island/island/model/served.dart";
import "package:island_tunnel/island_tunnel.dart";

extension SignedDirectoryCheck on SignedDirectory {
  static const freshFor = Duration(minutes: 5);

  static Uint8List signedBytes(List<int> directory) => Uint8List.fromList([
    ...utf8.encode("island/v1 directory"),
    0,
    ...directory,
  ]);

  Future<Located?> located({
    required Deployment at,
    required IslandTunnel tunnel,
    required DateTime now,
    bool fromHome = false,
  }) async {
    final Directory listed;
    try {
      listed = Directory.fromBuffer(directory);
    } on Object {
      return null;
    }
    final issued = DateTime.fromMillisecondsSinceEpoch(
      listed.issuedUnix.toInt() * 1000,
    );
    if (now.difference(issued).abs() > freshFor) {
      return null;
    }
    final genuine = await tunnel.lockVerify(
      ed25519Public: base64Decode(at.hubSigning.ed25519),
      mlDsaPublic: base64Decode(at.hubSigning.mlDsa),
      message: signedBytes(directory),
      ed25519Signature: Uint8List.fromList(ed25519Signature),
      mlDsaSignature: Uint8List.fromList(mlDsaSignature),
    );
    if (!genuine) {
      return null;
    }
    return (
      endpoints: {
        for (final seen in listed.seen)
          if (Plan.endpointFrom(seen.host, seen.port)
              case final String endpoint)
            seen.publicKey: endpoint,
      },
      hub: Plan.endpointFrom(listed.hubHost, listed.hubPort),
      hubName: listed.hubName.isEmpty ? null : listed.hubName,
      candidates: fromHome
          ? {
              for (final seen in listed.seen)
                seen.publicKey: Ladder.accepted(at.subnet, [
                  for (final candidate in seen.candidates)
                    ?Plan.endpointFrom(candidate.host, candidate.port),
                ]).unlock,
            }
          : null,
      starts: fromHome
          ? {
              for (final seen in listed.seen)
                seen.publicKey: base64Encode(seen.start),
            }
          : null,
      hubCandidates: fromHome
          ? Ladder.accepted(at.subnet, [
              for (final candidate in listed.hubCandidates)
                ?Plan.endpointFrom(candidate.host, candidate.port),
            ]).unlock
          : null,
      homeHeard: fromHome
          ? {
              for (final heard in listed.heard)
                heard.publicKey: heard.handshakeUnix.toInt() * 1000,
            }
          : null,
      services: fromHome
          ? [
              for (final service in listed.services)
                Served(
                  address: service.address,
                  name: service.name,
                  url: service.url,
                ),
            ]
          : null,
      drain: fromHome && listed.hasLogDrain() ? listed.logDrain : null,
      rosterVersion: listed.rosterVersion,
      rosterDigest: listed.rosterDigest,
      at: now,
    );
  }
}

typedef Located = ({
  Map<String, String> endpoints,
  String? hub,
  String? hubName,
  Map<String, List<String>>? candidates,
  Map<String, String>? starts,
  List<String>? hubCandidates,
  Map<String, int>? homeHeard,
  List<Served>? services,
  LogDrain? drain,
  Int64 rosterVersion,
  List<int> rosterDigest,
  DateTime at,
});
