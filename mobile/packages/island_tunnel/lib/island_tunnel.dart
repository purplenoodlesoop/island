import "dart:typed_data";

import "package:island_tunnel/src/channel_tunnel.dart";
import "package:island_tunnel/src/tunnel_event.dart";

export "package:island_tunnel/src/linux_scanner.dart" show IslandScanner;
export "package:island_tunnel/src/linux_tunnel.dart" show IslandTunnelLinux;
export "package:island_tunnel/src/tunnel_event.dart";

final class KeyPair {
  const KeyPair({required this.private, required this.public});

  final String private;
  final String public;
}

final class KemKeyPair {
  const KemKeyPair({required this.handle, required this.public});

  final int handle;
  final Uint8List public;
}

final class LockPublic {
  const LockPublic({required this.ed25519, required this.mlDsa});

  final Uint8List ed25519;
  final Uint8List mlDsa;
}

final class LockSignature {
  const LockSignature({required this.ed25519, required this.mlDsa});

  final Uint8List ed25519;
  final Uint8List mlDsa;
}

final class Encapsulation {
  const Encapsulation({required this.ciphertext, required this.secret});

  final Uint8List ciphertext;
  final Uint8List secret;
}

enum TunnelState {
  connected,
  connecting,
  disconnecting,
  disconnected;

  static TunnelState? named(String? name) =>
      values.where((state) => state.name == name).firstOrNull;

  bool get up => this == connected || this == connecting;
}

enum ExtensionPhase {
  idle,
  activating,
  approval,
  ready,
  failed;

  static ExtensionPhase? named(String? name) =>
      values.where((phase) => phase.name == name).firstOrNull;
}

final class ExtensionState {
  const ExtensionState(this.phase, {this.reason, this.detail});

  final ExtensionPhase phase;
  final String? reason;
  final String? detail;

  @override
  bool operator ==(Object other) =>
      other is ExtensionState &&
      other.phase == phase &&
      other.reason == reason &&
      other.detail == detail;

  @override
  int get hashCode => Object.hash(phase, reason, detail);
}

abstract interface class TunnelExtension {
  Future<ExtensionState?> extension();

  Future<void> openApproval();
}

abstract interface class TunnelTermux {
  Future<Map<Object?, Object?>> termux(List<String> arguments);
}

abstract interface class TunnelNetwork {
  Stream<List<String>> networkChanges();
}

abstract interface class TunnelEvents {
  Future<bool> pushes();

  Stream<TunnelEvent> events();
}

abstract interface class TunnelPort {
  Future<int?> listenPort();
}

abstract interface class TunnelSystem {
  Future<bool> applyChosen(String config, {String? edge});

  Future<bool> wanted();

  Future<void> setWanted({required bool on});

  Future<TunnelState?> state();

  Future<void> log(String category, String message, {bool error = false});

  /// The log, or more than what came [since] then: a platform may leave out what
  /// is older.
  Future<String> readLog({DateTime? since});

  Future<String?> lastError();
}

abstract interface class TunnelPlatform {
  Future<KeyPair> keyPair();

  Future<String> publicKey(String private);

  Future<Uint8List> x25519(String private, String peer);

  Future<KemKeyPair> kemKeyPair();

  Future<Uint8List> kemDecapsulate(int handle, Uint8List ciphertext);

  Future<Encapsulation> kemEncapsulate(Uint8List public);

  Future<LockPublic?> lockPublic();

  Future<LockPublic> lockCreate();

  Future<LockSignature> lockSign(Uint8List message, String reason);

  Future<LockPublic> lockPublicFromSeeds(Uint8List seeds);

  Future<LockSignature> lockSignWithSeeds(Uint8List seeds, Uint8List message);

  Future<void> copySecret(String text, Duration clearAfter);

  Future<bool> lockVerify({
    required Uint8List ed25519Public,
    required Uint8List mlDsaPublic,
    required Uint8List message,
    required Uint8List ed25519Signature,
    required Uint8List mlDsaSignature,
  });

  Future<bool> prepare();

  Future<void> apply(String config, {String? edge});

  Future<void> down();

  Future<String?> running();

  Future<Map<String, int>> handshakes();
}

final class IslandTunnel {
  const IslandTunnel();

  static TunnelPlatform platform = const ChannelTunnel();

  Future<KeyPair> keyPair() => platform.keyPair();

  Future<String> publicKey(String private) => platform.publicKey(private);

  Future<Uint8List> x25519(String private, String peer) =>
      platform.x25519(private, peer);

  Future<KemKeyPair> kemKeyPair() => platform.kemKeyPair();

  Future<Uint8List> kemDecapsulate(int handle, Uint8List ciphertext) =>
      platform.kemDecapsulate(handle, ciphertext);

  Future<Encapsulation> kemEncapsulate(Uint8List public) =>
      platform.kemEncapsulate(public);

  Future<LockPublic?> lockPublic() => platform.lockPublic();

  Future<LockPublic> lockCreate() => platform.lockCreate();

  Future<LockSignature> lockSign(Uint8List message, String reason) =>
      platform.lockSign(message, reason);

  Future<LockPublic> lockPublicFromSeeds(Uint8List seeds) =>
      platform.lockPublicFromSeeds(seeds);

  Future<LockSignature> lockSignWithSeeds(Uint8List seeds, Uint8List message) =>
      platform.lockSignWithSeeds(seeds, message);

  Future<void> copySecret(String text, Duration clearAfter) =>
      platform.copySecret(text, clearAfter);

  Future<bool> lockVerify({
    required Uint8List ed25519Public,
    required Uint8List mlDsaPublic,
    required Uint8List message,
    required Uint8List ed25519Signature,
    required Uint8List mlDsaSignature,
  }) => platform.lockVerify(
    ed25519Public: ed25519Public,
    mlDsaPublic: mlDsaPublic,
    message: message,
    ed25519Signature: ed25519Signature,
    mlDsaSignature: mlDsaSignature,
  );

  Future<bool> prepare() => platform.prepare();

  Future<bool> apply(String config, {String? edge}) => switch (platform) {
    final TunnelSystem system => system.applyChosen(config, edge: edge),
    final other => other.apply(config, edge: edge).then((_) => true),
  };

  Future<void> down() => platform.down();

  Future<String?> running() =>
      platform.running().timeout(answerWithin, onTimeout: () => null);

  Future<Map<String, int>?> handshakes() async {
    final read = await platform.handshakes().timeout(
      answerWithin,
      onTimeout: () => const {},
    );
    return read.isEmpty ? null : read;
  }

  Future<bool> wanted() async => switch (platform) {
    final TunnelSystem system => await system.wanted(),
    _ => true,
  };

  Future<void> setWanted({required bool on}) async {
    if (platform case final TunnelSystem system) {
      await system.setWanted(on: on);
    }
  }

  Future<TunnelState?> state() async => switch (platform) {
    final TunnelSystem system => await system.state().timeout(
      answerWithin,
      onTimeout: () => null,
    ),
    _ => null,
  };

  Future<void> log(
    String category,
    String message, {
    bool error = false,
  }) async {
    if (platform case final TunnelSystem system) {
      try {
        await system.log(category, message, error: error);
      } on Object catch (_) {
        return;
      }
    }
  }

  Future<String?> lastError() async {
    if (platform case final TunnelSystem system) {
      try {
        return await system.lastError().timeout(
          answerWithin,
          onTimeout: () => null,
        );
      } on Object catch (_) {
        return null;
      }
    }
    return null;
  }

  Future<Map<Object?, Object?>> termux(List<String> arguments) async =>
      switch (platform) {
        final TunnelTermux termux => await termux.termux(arguments),
        _ => const {"missing": "termux"},
      };

  Future<String> readLog({DateTime? since}) async => switch (platform) {
    final TunnelSystem system => await system.readLog(since: since),
    _ => "",
  };

  Future<ExtensionState?> extension() async => switch (platform) {
    final TunnelExtension system => await system.extension(),
    _ => null,
  };

  Future<void> openApproval() async {
    if (platform case final TunnelExtension system) {
      await system.openApproval();
    }
  }

  Future<int?> listenPort() async => switch (platform) {
    final TunnelPort system => await system.listenPort(),
    _ => null,
  };

  Stream<List<String>> networkChanges() => switch (platform) {
    final TunnelNetwork system =>
      system
          .networkChanges()
          .handleError((Object _) {})
          .distinct(
            (before, after) =>
                before.length == after.length &&
                before.toSet().containsAll(after),
          ),
    _ => const Stream.empty(),
  };

  Future<bool> pushes() async {
    if (platform case final TunnelEvents system) {
      try {
        return await system.pushes().timeout(
          answerWithin,
          onTimeout: () => false,
        );
      } on Object catch (_) {
        return false;
      }
    }
    return false;
  }

  Stream<TunnelEvent> events() => switch (platform) {
    final TunnelEvents system => system.events().handleError((Object _) {}),
    _ => const Stream.empty(),
  };

  static const answerWithin = Duration(seconds: 10);
}
