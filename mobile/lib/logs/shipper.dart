import "dart:async";
import "dart:convert";
import "dart:io";
import "dart:typed_data";

import "package:fast_immutable_collections/fast_immutable_collections.dart";
import "package:island/gen/island/v1/island.pb.dart";
import "package:island/island/model/keys.dart";
import "package:island/logs/model/web_frames.dart";
import "package:island_tunnel/island_tunnel.dart";

final class ShipFailed implements Exception {
  const ShipFailed(this.reason);

  final String reason;

  @override
  String toString() => reason;
}

final class Shipper {
  const Shipper(this.tunnel, this.own, this.private);

  final IslandTunnel tunnel;
  final String own;
  final String private;

  static const timeout = Duration(seconds: 30);

  Future<ShipRequest> sealed(LogDrain drain, IList<String> lines) async {
    final encapsulated = await tunnel.kemEncapsulate(
      Uint8List.fromList(drain.kemPublicKey),
    );
    final agreed = await tunnel.x25519(
      private,
      base64Encode(drain.x25519PublicKey),
    );
    final shared = Uint8List.fromList([...encapsulated.secret, ...agreed]);
    try {
      return ShipRequest(
        kemCiphertext: encapsulated.ciphertext,
        sealed: shared.sealed(
          "island/v1 log $own",
          LogBatch(lines: lines).writeToBuffer(),
        ),
      );
    } finally {
      shared.fillRange(0, shared.length, 0);
      agreed.fillRange(0, agreed.length, 0);
      encapsulated.secret.fillRange(0, encapsulated.secret.length, 0);
    }
  }

  Future<void> ship(LogDrain drain, IList<String> lines) async {
    final request = await sealed(drain, lines);
    final client = HttpClient()..connectionTimeout = timeout;
    try {
      final call = await client
          .postUrl(Uri.parse("${drain.url}/island.v1.Logs/Ship"))
          .timeout(timeout);
      call.headers
        ..contentType = ContentType("application", "grpc-web+proto")
        ..set("x-grpc-web", "1");
      call.add(WebFrames.framed(request.writeToBuffer()));
      final answer = await call.close().timeout(timeout);
      final body = await answer
          .expand((chunk) => chunk)
          .toList()
          .timeout(timeout);
      final status = switch (answer.headers.value("grpc-status")) {
        final String code => (
          code: int.tryParse(code) ?? 2,
          message: answer.headers.value("grpc-message") ?? "",
        ),
        null => body.status,
      };
      if (answer.statusCode != 200 || status == null || status.code != 0) {
        throw ShipFailed(
          "the log drain answered ${answer.statusCode}"
          "${status == null ? "" : ", ${status.code} ${status.message}"}",
        );
      }
    } finally {
      client.close(force: true);
    }
  }
}
