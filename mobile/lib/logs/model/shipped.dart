import "dart:isolate";

import "package:fast_immutable_collections/fast_immutable_collections.dart";
import "package:freezed_annotation/freezed_annotation.dart";

part "shipped.freezed.dart";
part "shipped.g.dart";

typedef Stamped = ({DateTime? at, String line});

typedef Filling = ({List<IList<String>> done, List<String> open, int size});

@freezed
abstract class Shipped with _$Shipped {
  const factory Shipped({
    required DateTime at,
    @Default(ISetConst({})) ISet<String> there,
  }) = _Shipped;

  const Shipped._();

  factory Shipped.fromJson(Map<String, Object?> json) =>
      _$ShippedFromJson(json);

  static const batchBytes = 120000;

  static const burstFor = Duration(seconds: 2);

  static const backstop = Duration(minutes: 1);

  static DateTime? stampOf(String line) =>
      DateTime.tryParse(line.split(" ").first)?.toUtc();

  /// A clock that is set back a little loses no line.
  static const slack = Duration(minutes: 10);

  /// Nothing before this is still to be sent.
  DateTime get from => at.subtract(slack);

  /// The end of the log, from the first line that is not older than [since] on.
  /// It reads backwards and so only that end: a log is shipped after each burst
  /// of lines, and has tens of thousands of them.
  static String tail(String log, DateTime since) {
    var start = log.length;
    var end = log.length;
    while (end > 0) {
      final first = end < 2 ? 0 : log.lastIndexOf("\n", end - 2) + 1;
      if (stampOf(log.substring(first, end)) case final DateTime at) {
        if (at.isBefore(since)) {
          break;
        }
        start = first;
      }
      end = first;
    }
    return log.substring(start);
  }

  static IList<Stamped> stamped(String log) => log
      .split("\n")
      .where((line) => line.trim().isNotEmpty)
      .fold(
        <Stamped>[],
        (kept, line) => kept
          ..add((
            at: stampOf(line) ?? (kept.isEmpty ? null : kept.last.at),
            line: line,
          )),
      )
      .lock;

  static Future<IList<IList<String>>> pending(String log, Shipped? shipped) =>
      Isolate.run(() => batches(unsent(log, shipped)));

  static IList<String> unsent(String log, Shipped? shipped) => [
    for (final entry in stamped(
      shipped == null ? log : tail(log, shipped.from),
    ))
      if (shipped == null || shipped._before(entry)) entry.line,
  ].toIList();

  bool _before(Stamped entry) => switch (entry.at) {
    final DateTime seen when seen.isAfter(at) => true,
    final DateTime seen when seen.isAtSameMomentAs(at) => !there.contains(
      entry.line,
    ),
    _ => false,
  };

  static IList<IList<String>> batches(IList<String> lines) {
    final filled = lines.fold<Filling>(
      (done: <IList<String>>[], open: <String>[], size: 0),
      (held, line) =>
          held.open.isNotEmpty && held.size + line.length > batchBytes
          ? (
              done: held.done..add(held.open.lock),
              open: [line],
              size: line.length,
            )
          : (
              done: held.done,
              open: held.open..add(line),
              size: held.size + line.length,
            ),
    );
    return [...filled.done, if (filled.open.isNotEmpty) filled.open.lock].lock;
  }

  static Shipped? through(IList<String> sent, Shipped? previous) {
    final known = [
      for (final entry in stamped(sent.join("\n")))
        if (entry.at case final DateTime seen) (at: seen, line: entry.line),
    ];
    if (known.isEmpty) {
      return previous;
    }
    final latest = known
        .map((entry) => entry.at)
        .reduce((one, other) => one.isAfter(other) ? one : other);
    final kept = previous != null && previous.at.isAtSameMomentAs(latest)
        ? previous.there
        : const ISetConst<String>({});
    return Shipped(
      at: latest,
      there: kept.addAll([
        for (final entry in known)
          if (entry.at.isAtSameMomentAs(latest)) entry.line,
      ]),
    );
  }
}
