import "package:fast_immutable_collections/fast_immutable_collections.dart";
import "package:freezed_annotation/freezed_annotation.dart";
import "package:island/island/model/status.dart";
import "package:island_tunnel/island_tunnel.dart";

part "way.freezed.dart";

/// How this device's traffic goes. Handshakes and the fresh keys of every two
/// minutes are no part of it: they change nothing about the way.
@freezed
abstract class Way with _$Way {
  const factory Way({
    required TunnelState? tunnel,
    required ExtensionPhase? extension,
    @Default(false) bool turning,
    @Default(false) bool starting,
    @Default(false) bool home,
    @Default(0) int attempt,
    String? hub,
    String? failure,
    String? pairing,
    @Default(ISetConst<String>({})) ISet<String> direct,
    @Default(ISetConst<String>({})) ISet<String> throughEdge,
  }) = _Way;

  const Way._();

  factory Way.of(
    Status status, {
    TunnelState? tunnel,
    ExtensionPhase? extension,
  }) {
    final way = Way(tunnel: tunnel, extension: extension);
    return switch (status) {
      StatusStopped() => way,
      StatusWorking() => way.copyWith(turning: true),
      final StatusRunning running => way.copyWith(
        starting: running.starting,
        home: running.home,
        attempt: running.attempt,
        hub: running.hub,
        failure: running.failure,
        pairing: running.pairing,
        direct: {
          for (final fellow in running.fellows)
            if (fellow.direct) fellow.publicKey,
        }.lock,
        throughEdge: {
          for (final fellow in running.fellows)
            if (fellow.throughEdge) fellow.publicKey,
        }.lock,
      ),
    };
  }

  /// Whether something is under way that ends by itself. A tunnel that is
  /// being started again is not such a thing: it may never come up, and each
  /// attempt is another way already.
  bool get moving =>
      turning ||
      extension == ExtensionPhase.activating ||
      tunnel == TunnelState.connecting ||
      tunnel == TunnelState.disconnecting;
}
