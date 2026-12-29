import "dart:async";
import "dart:convert";
import "dart:io";
import "dart:typed_data";

import "package:flutter/services.dart";
import "package:island_tunnel/island_tunnel.dart";

final class IslandTunnelLinux
    implements TunnelPlatform, TunnelSystem, TunnelNetwork, TunnelEvents {
  const IslandTunnelLinux({this.socket = defaultSocket});

  static const defaultSocket = "/run/island/tunnel.sock";
  static const helperMissing = "nohelper";
  static const _clipboard = MethodChannel("island/clipboard");
  static const _network = EventChannel("island/network");
  static const _helperMissing =
      "The island helper does not answer. Install it with "
      "`sudo island tunneld install`, then log in again so this user is in "
      "the group island.";

  final String socket;

  static void registerWith() {
    IslandTunnel.platform = const IslandTunnelLinux();
  }

  @override
  Stream<List<String>> networkChanges() =>
      _network.receiveBroadcastStream().map(
        (addresses) =>
            (addresses as List<Object?>).whereType<String>().toList(),
      );

  Future<Map<String, Object?>> _call(
    String call, [
    Map<String, Object?> fields = const {},
  ]) async {
    final Socket connection;
    try {
      connection = await Socket.connect(
        InternetAddress(socket, type: InternetAddressType.unix),
        0,
      );
    } on SocketException catch (error) {
      throw PlatformException(
        code: helperMissing,
        message: _helperMissing,
        details: error.toString(),
      );
    }
    try {
      final body = utf8.encode(jsonEncode({"call": call, ...fields}));
      final header = ByteData(4)..setUint32(0, body.length);
      connection
        ..add(header.buffer.asUint8List())
        ..add(body);
      await connection.flush();
      final answer = await _frame(connection);
      final reply = jsonDecode(utf8.decode(answer)) as Map<String, Object?>;
      if (reply["reply"] == "error") {
        throw PlatformException(
          code: reply["code"] as String? ?? "tunnel",
          message: reply["message"] as String?,
        );
      }
      return reply;
    } finally {
      connection.destroy();
    }
  }

  static Future<Uint8List> _frame(Socket connection) async {
    final received = BytesBuilder(copy: false);
    int? size;
    await for (final chunk in connection) {
      received.add(chunk);
      if (size == null && received.length >= 4) {
        size = ByteData.sublistView(received.toBytes(), 0, 4).getUint32(0);
      }
      if (size != null && received.length >= 4 + size) {
        return Uint8List.sublistView(received.toBytes(), 4, 4 + size);
      }
    }
    throw PlatformException(
      code: "tunnel",
      message: "The island helper closed the connection.",
    );
  }

  static String _encoded(Uint8List bytes) => base64Encode(bytes);

  static Uint8List _bytes(Object? value) => base64Decode(value! as String);

  static LockPublic _lock(Map<String, Object?> found) => LockPublic(
    ed25519: _bytes(found["ed25519"]),
    mlDsa: _bytes(found["mlDsa"]),
  );

  static LockSignature _signature(Map<String, Object?> found) => LockSignature(
    ed25519: _bytes(found["ed25519"]),
    mlDsa: _bytes(found["mlDsa"]),
  );

  @override
  Future<KeyPair> keyPair() async {
    final made = await _call("keyPair");
    return KeyPair(
      private: made["private"]! as String,
      public: made["public"]! as String,
    );
  }

  @override
  Future<String> publicKey(String private) async =>
      (await _call("publicKey", {"private": private}))["public"]! as String;

  @override
  Future<Uint8List> x25519(String private, String peer) async => _bytes(
    (await _call("x25519", {"private": private, "peer": peer}))["shared"],
  );

  @override
  Future<KemKeyPair> kemKeyPair() async {
    final made = await _call("kemKeyPair");
    return KemKeyPair(
      handle: made["handle"]! as int,
      public: _bytes(made["public"]),
    );
  }

  @override
  Future<Uint8List> kemDecapsulate(int handle, Uint8List ciphertext) async =>
      _bytes(
        (await _call("kemDecapsulate", {
          "handle": handle,
          "ciphertext": _encoded(ciphertext),
        }))["secret"],
      );

  @override
  Future<Encapsulation> kemEncapsulate(Uint8List public) async {
    final sealed = await _call("kemEncapsulate", {"public": _encoded(public)});
    return Encapsulation(
      ciphertext: _bytes(sealed["ciphertext"]),
      secret: _bytes(sealed["secret"]),
    );
  }

  @override
  Future<LockPublic?> lockPublic() async {
    final found = (await _call("lockPublic"))["lock"];
    return found == null ? null : _lock(found as Map<String, Object?>);
  }

  @override
  Future<LockPublic> lockCreate() async =>
      _lock((await _call("lockCreate"))["lock"]! as Map<String, Object?>);

  @override
  Future<LockSignature> lockSign(Uint8List message, String reason) async =>
      _signature(
        await _call("lockSign", {
          "message": _encoded(message),
          "reason": reason,
        }),
      );

  @override
  Future<LockPublic> lockPublicFromSeeds(Uint8List seeds) async {
    try {
      return _lock(
        (await _call("lockPublicFromSeeds", {
              "seeds": _encoded(seeds),
            }))["lock"]!
            as Map<String, Object?>,
      );
    } finally {
      seeds.fillRange(0, seeds.length, 0);
    }
  }

  @override
  Future<LockSignature> lockSignWithSeeds(
    Uint8List seeds,
    Uint8List message,
  ) async {
    try {
      return _signature(
        await _call("lockSignWithSeeds", {
          "seeds": _encoded(seeds),
          "message": _encoded(message),
        }),
      );
    } finally {
      seeds.fillRange(0, seeds.length, 0);
    }
  }

  @override
  Future<void> copySecret(String text, Duration clearAfter) =>
      _clipboard.invokeMethod<void>("copySecret", {
        "text": text,
        "seconds": clearAfter.inSeconds,
      });

  @override
  Future<bool> lockVerify({
    required Uint8List ed25519Public,
    required Uint8List mlDsaPublic,
    required Uint8List message,
    required Uint8List ed25519Signature,
    required Uint8List mlDsaSignature,
  }) async =>
      (await _call("lockVerify", {
        "ed25519Public": _encoded(ed25519Public),
        "mlDsaPublic": _encoded(mlDsaPublic),
        "message": _encoded(message),
        "ed25519Signature": _encoded(ed25519Signature),
        "mlDsaSignature": _encoded(mlDsaSignature),
      }))["valid"] ==
      true;

  Future<String?> secretRead(String key) async =>
      (await _call("secretRead", {"key": key}))["value"] as String?;

  Future<void> secretWrite(String key, String value) =>
      _call("secretWrite", {"key": key, "value": value});

  Future<void> secretDelete(String key) => _call("secretDelete", {"key": key});

  @override
  Future<bool> prepare() async => true;

  @override
  Future<void> apply(String config, {String? edge}) =>
      applyChosen(config, edge: edge);

  @override
  Future<bool> applyChosen(String config, {String? edge}) async =>
      (await _call("apply", {"config": config, "edge": edge}))["started"] !=
      false;

  @override
  Future<bool> wanted() async {
    try {
      return (await _call("wanted"))["on"] != false;
    } on PlatformException catch (error) {
      if (error.code == helperMissing) {
        return true;
      }
      rethrow;
    }
  }

  @override
  Future<void> setWanted({required bool on}) => _call("setWanted", {"on": on});

  @override
  Future<TunnelState?> state() async {
    try {
      return TunnelState.named((await _call("state"))["state"] as String?);
    } on PlatformException {
      return null;
    }
  }

  @override
  Future<void> log(String category, String message, {bool error = false}) =>
      _call("log", {"category": category, "message": message, "error": error});

  @override
  Future<String?> lastError() async {
    try {
      return (await _call("lastError"))["error"] as String?;
    } on PlatformException catch (error) {
      return error.code == helperMissing ? error.message : null;
    }
  }

  @override
  Future<String> readLog({DateTime? since}) async {
    try {
      return (await _call("readLog"))["text"] as String? ?? "";
    } on PlatformException {
      return "";
    }
  }

  @override
  Future<void> down() async {
    try {
      await _call("down");
    } on PlatformException catch (error) {
      if (error.code != helperMissing) {
        rethrow;
      }
    }
  }

  @override
  Future<String?> running() async {
    try {
      return (await _call("running"))["digest"] as String?;
    } on PlatformException {
      return null;
    }
  }

  @override
  Future<Map<String, int>> handshakes() async {
    try {
      final seen = (await _call("handshakes"))["handshakes"]! as Map;
      return {
        for (final MapEntry(:key, :value) in seen.entries)
          key as String: value as int,
      };
    } on PlatformException {
      return const {};
    }
  }

  // The helper's `watch` call: true once it answers `watching`, false on an
  // error reply (an older helper) or when the helper is missing.
  @override
  Future<bool> pushes() async {
    try {
      return (await _call("watch"))["reply"] == "watching";
    } on PlatformException {
      return false;
    }
  }

  // The frames after the `watching` reply, each one TunnelEvent; the helper
  // replays the state and every link at once. The stream ends when the helper
  // closes the connection, and cancelling it closes the connection.
  @override
  Stream<TunnelEvent> events() async* {
    final Socket connection;
    try {
      connection = await Socket.connect(
        InternetAddress(socket, type: InternetAddressType.unix),
        0,
      );
    } on SocketException {
      return;
    }
    try {
      final body = utf8.encode(jsonEncode({"call": "watch"}));
      connection
        ..add((ByteData(4)..setUint32(0, body.length)).buffer.asUint8List())
        ..add(body);
      await connection.flush();
      var replied = false;
      await for (final frame in _frames(connection)) {
        final Object? decoded;
        try {
          decoded = jsonDecode(utf8.decode(frame));
        } on FormatException {
          continue;
        }
        if (!replied) {
          replied = true;
          if (decoded case {"reply": "watching"}) {
            continue;
          }
          return;
        }
        switch (TunnelEvent.decoded(decoded)) {
          // The helper sends a handshake in Unix seconds; the app's events
          // carry milliseconds, as the helper's handshakes reply does.
          case LinkChanged(:final publicKey, :final handshake):
            yield LinkChanged(publicKey, handshake * 1000);
          case final TunnelEvent event:
            yield event;
          case null:
            break;
        }
      }
    } finally {
      connection.destroy();
    }
  }

  static Stream<Uint8List> _frames(Socket connection) async* {
    var buffered = Uint8List(0);
    await for (final chunk in connection) {
      buffered = Uint8List.fromList([...buffered, ...chunk]);
      while (buffered.length >= 4) {
        final size = ByteData.sublistView(buffered, 0, 4).getUint32(0);
        if (buffered.length < 4 + size) {
          break;
        }
        yield Uint8List.sublistView(buffered, 4, 4 + size);
        buffered = Uint8List.sublistView(buffered, 4 + size);
      }
    }
  }
}
