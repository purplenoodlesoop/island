import "dart:convert";
import "dart:io";

import "package:flutter/services.dart";
import "package:flutter_secure_storage/flutter_secure_storage.dart";
import "package:island/gen/island/v1/island.pb.dart";
import "package:island/island/model/held.dart";
import "package:island/island/model/kept_hub.dart";
import "package:island/logs/model/shipped.dart";
import "package:island_tunnel/island_tunnel.dart";

abstract interface class SecretStore {
  Future<String?> read({required String key});

  Future<void> write({required String key, required String value});

  Future<void> delete({required String key});
}

final class DeviceStore implements SecretStore {
  const DeviceStore();

  static const _storage = FlutterSecureStorage();

  @override
  Future<String?> read({required String key}) => _storage.read(key: key);

  @override
  Future<void> write({required String key, required String value}) =>
      _storage.write(key: key, value: value);

  @override
  Future<void> delete({required String key}) => _storage.delete(key: key);
}

final class HelperStore implements SecretStore {
  const HelperStore();

  static const _helper = IslandTunnelLinux();

  @override
  Future<String?> read({required String key}) async {
    try {
      return await _helper.secretRead(key);
    } on PlatformException catch (error) {
      if (error.code == IslandTunnelLinux.helperMissing) {
        return null;
      }
      rethrow;
    }
  }

  @override
  Future<void> write({required String key, required String value}) =>
      _helper.secretWrite(key, value);

  @override
  Future<void> delete({required String key}) => _helper.secretDelete(key);
}

class Keeper {
  const Keeper();

  static SecretStore store = Platform.isLinux
      ? const HelperStore()
      : const DeviceStore();
  static const _privateKey = "island.private-key";
  static const _membership = "island.membership";
  static const _edgeBase = "island.edge-base";
  static const _roster = "island.roster";
  static const _pendingEdge = "island.pending-edge";
  static const _pairs = "island.pairs";
  static const _history = "island.history";
  static const _hubEndpoint = "island.hub-endpoint";
  static const _hubCandidates = "island.hub-candidates";
  static const _confirmed = "island.confirmed";
  static const _network = "island.network";
  static const _logDrain = "island.log-drain";
  static const _shipped = "island.log-shipped";

  Future<Uint8List?> network() async {
    final stored = await store.read(key: _network);
    return stored == null ? null : base64Decode(stored);
  }

  Future<void> keepNetwork(List<int> encoded) =>
      store.write(key: _network, value: base64Encode(encoded));

  Future<Held> read() async {
    final privateKey = await store.read(key: _privateKey);
    final membership = await _membership_();
    if (privateKey == null || membership == null) {
      return const Held.none();
    }
    final base = await store.read(key: _edgeBase);
    if (base == null) {
      await store.write(key: _edgeBase, value: membership.edge.presharedKey);
    }
    return Held.member(
      privateKey: privateKey,
      membership: membership,
      edgeBase: base ?? membership.edge.presharedKey,
    );
  }

  Future<void> keep(
    String privateKey,
    Membership membership,
    String edgeBase,
  ) async {
    await store.write(key: _privateKey, value: privateKey);
    await store.write(key: _edgeBase, value: edgeBase);
    await _write(membership);
  }

  Future<void> rekeyed({required String edge, required String hub}) async {
    final membership = await _membership_();
    if (membership == null ||
        (membership.edge.presharedKey == edge &&
            membership.hub.presharedKey == hub)) {
      return;
    }
    membership
      ..edge.presharedKey = edge
      ..hub.presharedKey = hub;
    await _write(membership);
  }

  Future<SignedRoster?> roster() async {
    final stored = await store.read(key: _roster);
    return stored == null
        ? null
        : SignedRoster.fromBuffer(base64Decode(stored));
  }

  Future<void> keepRoster(SignedRoster signed) async {
    await store.write(
      key: _roster,
      value: base64Encode(signed.writeToBuffer()),
    );
    final kept = [...await history(), signed];
    await store.write(
      key: _history,
      value: jsonEncode([
        for (final each in kept.skip(kept.length > 32 ? kept.length - 32 : 0))
          base64Encode(each.writeToBuffer()),
      ]),
    );
  }

  Future<List<SignedRoster>> history() async {
    final stored = await store.read(key: _history);
    if (stored == null) {
      return const [];
    }
    return [
      for (final each in jsonDecode(stored) as List<Object?>)
        SignedRoster.fromBuffer(base64Decode("$each")),
    ];
  }

  Future<Map<String, String>> pairs() async {
    final stored = await store.read(key: _pairs);
    if (stored == null) {
      return const {};
    }
    return (jsonDecode(stored) as Map<String, Object?>).map(
      (key, value) => MapEntry(key, "$value"),
    );
  }

  Future<void> keepPairs(Map<String, String> pairs) =>
      store.write(key: _pairs, value: jsonEncode(pairs));

  Future<Map<String, String>> confirmed() async {
    final stored = await store.read(key: _confirmed);
    if (stored == null) {
      return {};
    }
    return (jsonDecode(stored) as Map<String, Object?>).map(
      (key, value) => MapEntry(key, "$value"),
    );
  }

  Future<void> keepConfirmed(Map<String, String> confirmed) =>
      store.write(key: _confirmed, value: jsonEncode(confirmed));

  Future<String?> hubEndpoint() => store.read(key: _hubEndpoint);

  Future<void> keepHubEndpoint(String endpoint) =>
      store.write(key: _hubEndpoint, value: endpoint);

  Future<KeptHub?> hubCandidates() async =>
      switch (await store.read(key: _hubCandidates)) {
        final String kept => KeptHub.fromJson(
          jsonDecode(kept) as Map<String, Object?>,
        ),
        null => null,
      };

  Future<void> keepHubCandidates(KeptHub kept) => kept.candidates.isEmpty
      ? store.delete(key: _hubCandidates)
      : store.write(
          key: _hubCandidates,
          value: jsonEncode(
            kept.copyWith(listedAt: kept.listedAt.toUtc()).toJson(),
          ),
        );

  Future<LogDrain?> logDrain() async =>
      switch (await store.read(key: _logDrain)) {
        final String kept => LogDrain.fromBuffer(base64Decode(kept)),
        null => null,
      };

  Future<void> keepLogDrain(LogDrain drain) =>
      store.write(key: _logDrain, value: base64Encode(drain.writeToBuffer()));

  Future<Shipped?> shipped() async => switch (await store.read(key: _shipped)) {
    final String kept => Shipped.fromJson(
      jsonDecode(kept) as Map<String, Object?>,
    ),
    null => null,
  };

  Future<void> keepShipped(Shipped shipped) =>
      store.write(key: _shipped, value: jsonEncode(shipped.toJson()));

  Future<String?> pendingEdge() => store.read(key: _pendingEdge);

  Future<void> keepPendingEdge(String? key) => key == null
      ? store.delete(key: _pendingEdge)
      : store.write(key: _pendingEdge, value: key);

  Future<void> forget() async {
    await store.delete(key: _privateKey);
    await store.delete(key: _membership);
    await store.delete(key: _edgeBase);
    await store.delete(key: _roster);
    await store.delete(key: _pendingEdge);
    await store.delete(key: _pairs);
    await store.delete(key: _history);
    await store.delete(key: _hubEndpoint);
    await store.delete(key: _hubCandidates);
    await store.delete(key: _confirmed);
    await store.delete(key: _logDrain);
    await store.delete(key: _shipped);
  }

  Future<Membership?> _membership_() async {
    final stored = await store.read(key: _membership);
    return stored == null ? null : Membership.fromBuffer(base64Decode(stored));
  }

  Future<void> _write(Membership membership) => store.write(
    key: _membership,
    value: base64Encode(membership.writeToBuffer()),
  );
}
