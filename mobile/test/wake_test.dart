import "dart:async";

import "package:caffeine/caffeine.dart";
import "package:fast_immutable_collections/fast_immutable_collections.dart";
import "package:flutter_secure_storage/flutter_secure_storage.dart";
import "package:flutter_test/flutter_test.dart";
import "package:island/follow/follower.dart";
import "package:island/follow/keys.dart";
import "package:island/follow/local.dart";
import "package:island/follow/wake.dart";
import "package:island/island/edge.dart";
import "package:island/island/store/following.dart";
import "package:island/island/store/sampler.dart";
import "package:island/logs/model/shipped.dart";
import "package:island/logs/store/shipping.dart";
import "package:island_tunnel/island_tunnel.dart";

final class _Quiet implements TunnelPlatform {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

final class _Rejoining extends Rejoiner {
  _Rejoining(this.steps);

  final List<String> steps;

  @override
  Future<bool> rejoin(StoreAcc<Object?> ctx) async {
    await Future<void>.delayed(Duration.zero);
    steps.add("rejoin");
    return true;
  }
}

void main() {
  setUp(() => IslandTunnel.platform = _Quiet());

  ({Scope scope, List<String> steps}) chain() {
    final steps = <String>[];
    final fake = Store<Rejoiner>.accum(
      (_) => _Rejoining(steps),
      debugLabel: "fakeRejoiner",
    );
    final scope = Scope(overrides: {rejoiner.overrideWith(fake)})
      ..listen(pairingDue, (_) => steps.add("pair"))
      ..listen(homeDirectoryDue, (_) => steps.add("directory"))
      ..listen(shippingDue, (_) => steps.add("logs"))
      ..read(active)
      ..read(wakeChain);
    activeSet(scope, true);
    return (scope: scope, steps: steps);
  }

  for (final (name, fire) in [
    ("a wake", (Scope scope) => scope.fire(deviceWoke, null)),
    (
      "a network change",
      (Scope scope) => networkChanged(scope, const IListConst(["10.0.0.2"])),
    ),
    ("the tunnel starting", (Scope scope) => scope.fire(tunnelStarted, null)),
    (
      "the system saying the tunnel is connected",
      (Scope scope) => systemRead(scope, (state: TunnelState.connected)),
    ),
  ]) {
    test("$name rejoins, pairs, reopens the directory, ships logs", () async {
      final (:scope, :steps) = chain();
      addTearDown(scope.dispose);
      fire(scope);
      await pumpEventQueue();
      expect(steps, ["rejoin", "pair", "directory", "logs"]);
    });
  }

  test(
    "a tunnel the system brings back connected, as after an upgrade replaced "
    "its extension, runs the start chain again; staying connected does not",
    () async {
      final (:scope, :steps) = chain();
      addTearDown(scope.dispose);
      systemRead(scope, (state: TunnelState.connected));
      await pumpEventQueue();
      systemRead(scope, (state: TunnelState.connected));
      await pumpEventQueue();
      expect(steps, ["rejoin", "pair", "directory", "logs"]);
      steps.clear();
      systemRead(scope, (state: TunnelState.disconnected));
      await pumpEventQueue();
      expect(steps, isEmpty);
      systemRead(scope, (state: TunnelState.connected));
      await pumpEventQueue();
      expect(steps, ["rejoin", "pair", "directory", "logs"]);
    },
  );

  test("nothing runs while island is off", () async {
    final (:scope, :steps) = chain();
    addTearDown(scope.dispose);
    activeSet(scope, false);
    await pumpEventQueue();
    deviceWoke(scope);
    await pumpEventQueue();
    expect(steps, isEmpty);
  });

  testWidgets("a burst of lines is shipped once, a moment after the last", (
    tester,
  ) async {
    FlutterSecureStorage.setMockInitialValues({});
    final scope = Scope();
    addTearDown(scope.dispose);
    var due = 0;
    scope
      ..listen(shippingDue, (_) => due++)
      ..read(active)
      ..read(logShipping);
    for (var line = 0; line < 5; line++) {
      logWritten(scope);
      await tester.pump(const Duration(milliseconds: 500));
    }
    expect(due, 0);
    await tester.pump(Shipped.burstFor - const Duration(milliseconds: 500));
    expect(due, 1);
    await tester.pump(const Duration(minutes: 5));
    expect(due, 1);
  });

  test("the tunnel's pushes are read, anything else is dropped", () {
    expect(
      [
        {"event": "state", "state": "connected"},
        {"event": "link", "key": "home", "handshake": 1795700000000},
        {"event": "unanswered", "key": "laptop"},
        {"event": "wake"},
        {"event": "log", "line": "a line"},
        {"event": "state", "state": "sideways"},
        {"event": "link", "key": "home"},
        "wake",
      ].map(TunnelEvent.decoded),
      [
        const TunnelStateChanged(TunnelState.connected),
        const LinkChanged("home", 1795700000000),
        const LinkUnanswered("laptop"),
        const DeviceWoke(),
        const LogWritten("a line"),
        null,
        null,
        null,
      ],
    );
  });

  group("the tunnel as the system shows it", () {
    late _System os;
    setUp(() {
      os = _System();
      IslandTunnel.platform = os;
      FlutterSecureStorage.setMockInitialValues({});
    });

    testWidgets("island off: a tunnel the system brings up is taken down, "
        "and the screen shows plain off again", (tester) async {
      final scope = Scope();
      addTearDown(scope.dispose);
      scope.read(system);
      await tester.pump(const Duration(seconds: 5));
      expect(scope.read(system), TunnelState.disconnected);
      os._shown = TunnelState.connected;
      await tester.pump(const Duration(seconds: 5));
      expect(os._downs, 1);
      expect(scope.read(system), TunnelState.disconnected);
    });

    testWidgets("launched off, then started from outside: the screen follows "
        "the system without island being on here", (tester) async {
      os._choice = true;
      final scope = Scope();
      addTearDown(scope.dispose);
      scope.read(system);
      await tester.pump(const Duration(seconds: 5));
      expect(scope.read(system), TunnelState.disconnected);
      os._shown = TunnelState.connected;
      await tester.pump(const Duration(seconds: 5));
      expect(scope.read(system), TunnelState.connected);
      expect(os._downs, 0);
    });

    testWidgets("a tunnel that pushes is never read on a timer", (
      tester,
    ) async {
      os
        .._pushing = true
        .._choice = true;
      final scope = Scope();
      addTearDown(scope.dispose);
      scope.read(system);
      await tester.pump();
      final reads = os._reads;
      await tester.pump(const Duration(minutes: 5));
      expect(os._reads, reads);
      os
        .._shown = TunnelState.connected
        ..push(const TunnelStateChanged(TunnelState.connected));
      await tester.pump();
      expect(scope.read(system), TunnelState.connected);
    });

    testWidgets("a watch that ends goes back to reading every five seconds, "
        "and watches again once pushes answers true", (tester) async {
      os
        .._pushing = true
        .._choice = true;
      final scope = Scope();
      addTearDown(scope.dispose);
      scope.read(system);
      await tester.pump();
      expect(scope.read(linkSampler), isTrue);
      final watched = os._reads;
      await tester.pump(const Duration(minutes: 5));
      expect(os._reads, watched);

      os
        .._pushing = false
        ..end();
      await tester.pump();
      expect(scope.read(linkSampler), isFalse);
      final ended = os._reads;
      await tester.pump(const Duration(seconds: 5));
      await tester.pump(const Duration(seconds: 5));
      expect(os._reads, greaterThan(ended));
      expect(os._asked, greaterThan(1));

      os._pushing = true;
      await tester.pump(const Duration(seconds: 5));
      await tester.pump();
      expect(scope.read(linkSampler), isTrue);
      final again = os._reads;
      await tester.pump(const Duration(minutes: 5));
      expect(os._reads, again);
      os
        .._shown = TunnelState.connected
        ..push(const TunnelStateChanged(TunnelState.connected));
      await tester.pump();
      expect(scope.read(system), TunnelState.connected);
    });

    testWidgets("a link pushed as 0 is no longer alive", (tester) async {
      os
        .._pushing = true
        .._choice = true;
      final scope = Scope();
      addTearDown(scope.dispose);
      scope
        ..read(linkSampler)
        ..read(links);
      await tester.pump();
      final recent = DateTime.now().millisecondsSinceEpoch - 10000;
      os
        ..push(LinkChanged("home", recent))
        ..push(LinkChanged("edge", recent));
      await tester.pump();
      expect(scope.read(links), {"home", "edge"}.toISet());
      os.push(const LinkChanged("home", 0));
      await tester.pump();
      expect(scope.read(links), {"edge"}.toISet());
    });
  });

  test("two rejoins in one second are issued on two seconds", () {
    expect(Edge.rejoinIssued(100, 0), 100);
    expect(Edge.rejoinIssued(100, 100), 101);
    expect(Edge.rejoinIssued(100, 101), 102);
    expect(Edge.rejoinIssued(105, 101), 105);
  });
}

final class _System implements TunnelPlatform, TunnelSystem, TunnelEvents {
  var _shown = TunnelState.disconnected;
  var _choice = false;
  var _pushing = false;
  var _downs = 0;
  var _reads = 0;
  var _pushes = StreamController<TunnelEvent>.broadcast();
  var _asked = 0;

  void push(TunnelEvent event) => _pushes.add(event);

  void end() {
    unawaited(_pushes.close());
    _pushes = StreamController<TunnelEvent>.broadcast();
  }

  @override
  Future<TunnelState?> state() async {
    _reads++;
    return _shown;
  }

  @override
  Future<bool> wanted() async => _choice;

  @override
  Future<void> down() async {
    _downs++;
    _shown = TunnelState.disconnected;
  }

  @override
  Future<bool> pushes() async {
    _asked++;
    return _pushing;
  }

  @override
  Stream<TunnelEvent> events() => _pushes.stream;

  @override
  Future<void> log(String category, String message, {bool error = false}) =>
      Future.value();

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
