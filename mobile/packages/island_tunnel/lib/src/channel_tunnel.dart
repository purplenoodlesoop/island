import "package:flutter/services.dart";
import "package:island_tunnel/island_tunnel.dart";

final class ChannelTunnel
    implements
        TunnelPlatform,
        TunnelSystem,
        TunnelExtension,
        TunnelNetwork,
        TunnelEvents,
        TunnelPort,
        TunnelTermux {
  const ChannelTunnel();

  static const _channel = MethodChannel("island/tunnel");
  static const _network = EventChannel("island/network");
  static const _events = EventChannel("island/events");

  @override
  Future<bool> pushes() async {
    try {
      return await _channel.invokeMethod<bool>("pushes") ?? false;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }

  @override
  Stream<TunnelEvent> events() => _events.receiveBroadcastStream().expand(
    (pushed) => [?TunnelEvent.decoded(pushed)],
  );

  @override
  Stream<List<String>> networkChanges() =>
      _network.receiveBroadcastStream().map(
        (addresses) =>
            (addresses as List<Object?>).whereType<String>().toList(),
      );

  @override
  Future<Map<Object?, Object?>> termux(List<String> arguments) async =>
      await _channel.invokeMapMethod<Object?, Object?>("termux", {
        "arguments": arguments,
      }) ??
      const {"missing": "answer"};

  @override
  Future<KeyPair> keyPair() async {
    final pair = await _channel.invokeMapMethod<String, String>("keyPair");
    return KeyPair(private: pair!["private"]!, public: pair["public"]!);
  }

  @override
  Future<String> publicKey(String private) async =>
      (await _channel.invokeMethod<String>("publicKey", private))!;

  @override
  Future<Uint8List> x25519(String private, String peer) async => (await _channel
      .invokeMethod<Uint8List>("x25519", {"private": private, "peer": peer}))!;

  @override
  Future<KemKeyPair> kemKeyPair() async {
    final pair = await _channel.invokeMapMethod<String, Object>("kemKeyPair");
    return KemKeyPair(
      handle: pair!["handle"]! as int,
      public: pair["public"]! as Uint8List,
    );
  }

  @override
  Future<Uint8List> kemDecapsulate(int handle, Uint8List ciphertext) async =>
      (await _channel.invokeMethod<Uint8List>("kemDecapsulate", {
        "handle": handle,
        "ciphertext": ciphertext,
      }))!;

  @override
  Future<Encapsulation> kemEncapsulate(Uint8List public) async {
    final made = await _channel.invokeMapMethod<String, Object>(
      "kemEncapsulate",
      public,
    );
    return Encapsulation(
      ciphertext: made!["ciphertext"]! as Uint8List,
      secret: made["secret"]! as Uint8List,
    );
  }

  @override
  Future<LockPublic?> lockPublic() async =>
      _lock(await _channel.invokeMapMethod<String, Object>("lockPublic"));

  @override
  Future<LockPublic> lockCreate() async =>
      _lock(await _channel.invokeMapMethod<String, Object>("lockCreate"))!;

  @override
  Future<LockSignature> lockSign(Uint8List message, String reason) async {
    final signed = await _channel.invokeMapMethod<String, Object>("lockSign", {
      "message": message,
      "reason": reason,
    });
    return LockSignature(
      ed25519: signed!["ed25519"]! as Uint8List,
      mlDsa: signed["mlDsa"]! as Uint8List,
    );
  }

  @override
  Future<LockPublic> lockPublicFromSeeds(Uint8List seeds) async => _lock(
    await _channel.invokeMapMethod<String, Object>(
      "lockPublicFromSeeds",
      seeds,
    ),
  )!;

  @override
  Future<LockSignature> lockSignWithSeeds(
    Uint8List seeds,
    Uint8List message,
  ) async {
    final signed = await _channel.invokeMapMethod<String, Object>(
      "lockSignWithSeeds",
      {"seeds": seeds, "message": message},
    );
    return LockSignature(
      ed25519: signed!["ed25519"]! as Uint8List,
      mlDsa: signed["mlDsa"]! as Uint8List,
    );
  }

  @override
  Future<void> copySecret(String text, Duration clearAfter) =>
      _channel.invokeMethod<void>("copySecret", {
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
      await _channel.invokeMethod<bool>("lockVerify", {
        "ed25519Public": ed25519Public,
        "mlDsaPublic": mlDsaPublic,
        "message": message,
        "ed25519Signature": ed25519Signature,
        "mlDsaSignature": mlDsaSignature,
      }) ??
      false;

  static LockPublic? _lock(Map<String, Object>? found) => found == null
      ? null
      : LockPublic(
          ed25519: found["ed25519"]! as Uint8List,
          mlDsa: found["mlDsa"]! as Uint8List,
        );

  @override
  Future<bool> prepare() async =>
      await _channel.invokeMethod<bool>("prepare") ?? false;

  @override
  Future<void> apply(String config, {String? edge}) =>
      applyChosen(config, edge: edge);

  @override
  Future<bool> applyChosen(String config, {String? edge}) async =>
      await _channel.invokeMethod<bool>("apply", {
        "config": config,
        if (edge != null) "edge": edge,
      }) ??
      true;

  @override
  Future<void> down() => _channel.invokeMethod<void>("down");

  @override
  Future<String?> running() => _channel.invokeMethod<String>("running");

  @override
  Future<int?> listenPort() async {
    try {
      return await _channel.invokeMethod<int>("listenPort");
    } on MissingPluginException {
      return null;
    } on PlatformException {
      return null;
    }
  }

  @override
  Future<Map<String, int>> handshakes() async =>
      await _channel.invokeMapMethod<String, int>("handshakes") ?? const {};

  @override
  Future<bool> wanted() async {
    try {
      return await _channel.invokeMethod<bool>("wanted") ?? true;
    } on MissingPluginException {
      return true;
    }
  }

  @override
  Future<void> setWanted({required bool on}) async {
    try {
      await _channel.invokeMethod<void>("setWanted", on);
    } on MissingPluginException {
      return;
    }
  }

  @override
  Future<TunnelState?> state() async {
    try {
      return TunnelState.named(await _channel.invokeMethod<String>("state"));
    } on MissingPluginException {
      return null;
    }
  }

  @override
  Future<void> log(String category, String message, {bool error = false}) =>
      _channel.invokeMethod<void>("log", {
        "category": category,
        "message": message,
        "error": error,
      });

  @override
  Future<String?> lastError() async {
    try {
      return await _channel.invokeMethod<String>("lastError");
    } on MissingPluginException {
      return null;
    }
  }

  @override
  Future<ExtensionState?> extension() async {
    try {
      final shown = await _channel.invokeMapMethod<String, String>("extension");
      return switch (ExtensionPhase.named(shown?["state"])) {
        final ExtensionPhase phase => ExtensionState(
          phase,
          reason: shown?["reason"],
          detail: shown?["detail"],
        ),
        null => null,
      };
    } on MissingPluginException {
      return null;
    }
  }

  @override
  Future<void> openApproval() async {
    try {
      await _channel.invokeMethod<void>("openApproval");
    } on MissingPluginException {
      return;
    }
  }

  @override
  Future<String> readLog({DateTime? since}) async {
    try {
      return await _channel.invokeMethod<String>("readLog", {
            "since": ?since?.millisecondsSinceEpoch,
          }) ??
          "";
    } on MissingPluginException {
      return "";
    }
  }
}
