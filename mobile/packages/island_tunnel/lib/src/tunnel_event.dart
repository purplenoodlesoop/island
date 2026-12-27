import "package:island_tunnel/island_tunnel.dart";

sealed class TunnelEvent {
  const TunnelEvent();

  static TunnelEvent? decoded(Object? pushed) => switch (pushed) {
    {"event": "state", "state": final String name} => switch (TunnelState.named(
      name,
    )) {
      final TunnelState state => TunnelStateChanged(state),
      null => null,
    },
    {"event": "link", "key": final String key, "handshake": final int at} =>
      LinkChanged(key, at),
    {"event": "unanswered", "key": final String key} => LinkUnanswered(key),
    {"event": "wake"} => const DeviceWoke(),
    {"event": "log", "line": final String line} => LogWritten(line),
    _ => null,
  };
}

final class TunnelStateChanged extends TunnelEvent {
  const TunnelStateChanged(this.state);

  final TunnelState state;

  @override
  bool operator ==(Object other) =>
      other is TunnelStateChanged && other.state == state;

  @override
  int get hashCode => state.hashCode;
}

final class LinkChanged extends TunnelEvent {
  const LinkChanged(this.publicKey, this.handshake);

  final String publicKey;
  final int handshake;

  @override
  bool operator ==(Object other) =>
      other is LinkChanged &&
      other.publicKey == publicKey &&
      other.handshake == handshake;

  @override
  int get hashCode => Object.hash(publicKey, handshake);
}

final class LinkUnanswered extends TunnelEvent {
  const LinkUnanswered(this.publicKey);

  final String publicKey;

  @override
  bool operator ==(Object other) =>
      other is LinkUnanswered && other.publicKey == publicKey;

  @override
  int get hashCode => publicKey.hashCode;
}

final class DeviceWoke extends TunnelEvent {
  const DeviceWoke();

  @override
  bool operator ==(Object other) => other is DeviceWoke;

  @override
  int get hashCode => 0;
}

final class LogWritten extends TunnelEvent {
  const LogWritten(this.line);

  final String line;

  @override
  bool operator ==(Object other) => other is LogWritten && other.line == line;

  @override
  int get hashCode => line.hashCode;
}
