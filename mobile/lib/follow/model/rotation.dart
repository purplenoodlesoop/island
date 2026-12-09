import "package:freezed_annotation/freezed_annotation.dart";

part "rotation.freezed.dart";

@freezed
abstract class Rotation with _$Rotation {
  const factory Rotation({String? fallback, DateTime? switched}) = _Rotation;

  const Rotation._();

  static const every = Duration(minutes: 2);

  static const staleAfter = Duration(seconds: 200);

  static const backstop = Duration(minutes: 1);

  static const homeWithin = Duration(seconds: 60);

  static Duration homeRetryAfter(int failed) => failed > 4
      ? const Duration(seconds: 60)
      : Duration(seconds: 5 << (failed - 1));

  bool silent(int handshakeMillis, DateTime now) {
    final since = switched;
    if (fallback == null || since == null) {
      return false;
    }
    final handshake = DateTime.fromMillisecondsSinceEpoch(handshakeMillis);
    return !handshake.isAfter(since) &&
        now.difference(since) >= staleAfter &&
        now.difference(handshake) >= staleAfter;
  }

  bool heard(int handshakeMillis) {
    final since = switched;
    return fallback != null &&
        since != null &&
        DateTime.fromMillisecondsSinceEpoch(handshakeMillis).isAfter(since);
  }
}

@freezed
sealed class Rotated with _$Rotated {
  const factory Rotated.confirmed(String key) = RotatedConfirmed;

  const factory Rotated.refused() = RotatedRefused;

  const factory Rotated.unanswered(String key) = RotatedUnanswered;
}
