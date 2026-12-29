import "package:fast_immutable_collections/fast_immutable_collections.dart";
import "package:flutter/services.dart";
import "package:flutter_test/flutter_test.dart";
import "package:island/logs/model/shipped.dart";
import "package:island_tunnel/island_tunnel.dart";

void main() {
  const log =
      "2026-12-08T11:00:00.000+02:00 app follow: up\n"
      "  its second line\n"
      "\n"
      "2026-12-08T09:00:01Z tunnel tunnel: a link is silent\n";

  test("nothing shipped yet sends every line", () {
    expect(Shipped.unsent(log, null), [
      "2026-12-08T11:00:00.000+02:00 app follow: up",
      "  its second line",
      "2026-12-08T09:00:01Z tunnel tunnel: a link is silent",
    ]);
  });

  test("what was shipped is not sent again, even across time zones", () {
    final first = Shipped.unsent(log, null);
    final shipped = Shipped.through(first.take(2).toIList(), null);
    expect(shipped?.at, DateTime.utc(2026, 12, 8, 9));
    expect(Shipped.unsent(log, shipped), [
      "2026-12-08T09:00:01Z tunnel tunnel: a link is silent",
    ]);
    expect(Shipped.unsent(log, Shipped.through(first, shipped)), isEmpty);
  });

  test("a line at the same moment as the last shipped one still goes", () {
    final shipped = Shipped.through(
      IList(const ["2026-12-08T09:00:00Z app follow: one"]),
      null,
    );
    expect(
      Shipped.unsent(
        "2026-12-08T09:00:00Z app follow: one\n"
        "2026-12-08T09:00:00Z tunnel follow: two",
        shipped,
      ),
      ["2026-12-08T09:00:00Z tunnel follow: two"],
    );
  });

  test("batches stay under the size and keep every line in order", () {
    final lines = IList([for (var at = 0; at < 300; at++) "${"x" * 1000} $at"]);
    final batches = Shipped.batches(lines);
    expect(batches.length, greaterThan(1));
    expect(batches.expand((batch) => batch).toList(), lines.toList());
    for (final batch in batches) {
      expect(
        batch.fold<int>(0, (size, line) => size + line.length),
        lessThanOrEqualTo(Shipped.batchBytes),
      );
    }
  });

  String lineAt(int second) {
    final at = DateTime.utc(2026, 12, 8).add(Duration(seconds: second));
    return "${at.toIso8601String()} tunnel tunnel: line $second\n";
  }

  test("a full log costs what is new in it, not what is old", () {
    final full = [for (var at = 0; at < 60000; at++) lineAt(at)].join();
    final shipped = Shipped(at: DateTime.utc(2026, 12, 8, 16, 39, 50));
    Duration taken(void Function() work) {
      final watch = Stopwatch()..start();
      work();
      return watch.elapsed;
    }

    final whole = taken(() => Shipped.unsent(full, null));
    final end = taken(
      () => expect(Shipped.unsent(full, shipped), [
        for (var at = 59990; at < 60000; at++) lineAt(at).trim(),
      ]),
    );
    expect(end * 10, lessThan(whole));
  });

  test("the end of a log keeps the lines that go on", () {
    final log = "${lineAt(0)}${lineAt(100)}  its second line\n${lineAt(200)}";
    DateTime since(int second) =>
        DateTime.utc(2026, 12, 8).add(Duration(seconds: second));
    expect(
      Shipped.tail(log, since(100)),
      "${lineAt(100)}  its second line\n${lineAt(200)}",
    );
    expect(Shipped.tail(log, since(150)), lineAt(200));
    expect(Shipped.tail(log, since(300)), "");
    expect(Shipped.tail(log, since(-1)), log);
    expect(Shipped.tail("", since(0)), "");
  });

  test("the tunnel is asked only for what may still be unsent", () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    const channel = MethodChannel("island/tunnel");
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    final asked = <Object?>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      asked.add(call.arguments);
      return "";
    });
    final shipped = Shipped(at: DateTime.utc(2026, 12, 8, 9));
    await const IslandTunnel().readLog(since: shipped.from);
    messenger.setMockMethodCallHandler(channel, null);
    expect(asked, [
      {"since": DateTime.utc(2026, 12, 8, 8, 50).millisecondsSinceEpoch},
    ]);
  });

  test("the cursor survives being kept", () {
    final shipped = Shipped(
      at: DateTime.utc(2026, 12, 8, 9),
      there: ISet(const ["a line"]),
    );
    expect(Shipped.fromJson(shipped.toJson()), shipped);
  });
}
