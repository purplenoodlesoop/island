import "package:fast_immutable_collections/fast_immutable_collections.dart";
import "package:freezed_annotation/freezed_annotation.dart";

part "shipped.freezed.dart";
part "shipped.g.dart";

typedef Stamped = ({DateTime? at, String line});

typedef Filling = ({IList<IList<String>> done, IList<String> open, int size});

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

  static DateTime? stampOf(String line) =>
      DateTime.tryParse(line.split(" ").first)?.toUtc();

  static IList<Stamped> stamped(String log) => log
      .split("\n")
      .where((line) => line.trim().isNotEmpty)
      .fold(
        const IListConst<Stamped>([]),
        (kept, line) => kept.add((
          at: stampOf(line) ?? (kept.isEmpty ? null : kept.last.at),
          line: line,
        )),
      );

  static IList<String> unsent(String log, Shipped? shipped) => [
    for (final entry in stamped(log))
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
      (
        done: const IListConst<IList<String>>([]),
        open: const IListConst<String>([]),
        size: 0,
      ),
      (held, line) =>
          held.open.isNotEmpty && held.size + line.length > batchBytes
          ? (
              done: held.done.add(held.open),
              open: IList([line]),
              size: line.length,
            )
          : (
              done: held.done,
              open: held.open.add(line),
              size: held.size + line.length,
            ),
    );
    return filled.open.isEmpty ? filled.done : filled.done.add(filled.open);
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
