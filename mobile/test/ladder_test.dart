import "dart:async";
import "dart:convert";

import "package:caffeine/caffeine.dart";
import "package:fast_immutable_collections/fast_immutable_collections.dart";
import "package:fixnum/fixnum.dart";
import "package:flutter_secure_storage/flutter_secure_storage.dart";
import "package:flutter_test/flutter_test.dart";
import "package:island/follow/directory.dart";
import "package:island/follow/follower.dart" as follow;
import "package:island/island/model/deployment.dart";
import "package:island/island/model/facts.dart";
import "package:island/island/model/ladder.dart";
import "package:island/island/model/plan.dart";
import "package:island/island/model/status.dart";
import "package:island/island/store/sampler.dart";
import "package:island_tunnel/island_tunnel.dart";

void main() {
  const psk = "bYX56xPXN4RGNAWG9Y2MU5qsTUhEB5pEozDvEMDbPao=";
  const serverKey = "NLEJ+0xTotzw2wlKEh1zJis856G4Vi4toOXgwiCkGlw=";
  const plan = Plan(
    privateKey: "private=",
    address: "10.20.0.22",
    prefix: 24,
    dns: "10.20.0.1",
    hub: Side(
      publicKey: "hub=",
      presharedKey: psk,
      allowedIps: IListConst(["10.20.0.0/24"]),
    ),
    edge: Side(
      publicKey: "edge=",
      presharedKey: psk,
      allowedIps: IListConst(["10.20.0.3/32"]),
    ),
  );
  const server = MachinePin(
    name: "server",
    address: "10.20.0.2",
    publicKey: serverKey,
  );

  Located seen({Map<String, List<String>>? candidates}) => (
    endpoints: {serverKey: "203.0.113.1:40000"},
    hub: null,
    candidates: candidates,
    starts: null,
    hubCandidates: null,
    hubListedAt: null,
    homeHeard: null,
    services: null,
    hubName: null,
    rosterVersion: Int64(1),
    rosterDigest: const <int>[],
    at: DateTime.now(),
  );

  test("the ladder tries the shared LAN first, then the public endpoint", () {
    expect(
      Ladder.of(
        ["192.168.1.40", "172.17.0.1"],
        "203.0.113.1:40000",
        ["172.17.0.1:51841", "10.9.9.9:51841", "192.168.1.20:51841"],
      ),
      const Ladder(
        tries: IListConst([
          "192.168.1.20:51841",
          "203.0.113.1:40000",
          "10.9.9.9:51841",
        ]),
        rest: "203.0.113.1:40000",
      ),
    );
    expect(Ladder.of(const [], null, const []), isNull);
  });

  test("an endpoint home only saw on its own network is no local rung", () {
    expect(
      Ladder.of(
        ["192.168.1.40"],
        "192.168.1.1:51842",
        ["192.168.1.47:51842", "203.0.113.9:51842"],
      ),
      const Ladder(
        tries: IListConst(["192.168.1.47:51842", "203.0.113.9:51842"]),
        rest: "192.168.1.47:51842",
      ),
    );
    expect(Ladder.of(["192.168.1.40"], "192.168.1.1:51842", const []), isNull);
    expect(
      Ladder.observed("192.168.1.47:51842", ["192.168.1.47:51842"]),
      "192.168.1.47:51842",
    );
    expect(
      Ladder.observed("192.168.1.1:51842", ["192.168.1.47:51842"]),
      isNull,
    );
    expect(
      Ladder.observed("198.51.100.7:51842", const []),
      "198.51.100.7:51842",
    );
    final met = plan
        .sited(const IListConst(["10.0.0.5"]))
        .located(
          (
            endpoints: {serverKey: "192.168.1.1:51842"},
            hub: null,
            candidates: {
              serverKey: ["192.168.1.47:51842"],
            },
            starts: null,
            hubCandidates: null,
            hubListedAt: null,
            homeHeard: null,
            services: null,
            hubName: null,
            rosterVersion: Int64(1),
            rosterDigest: const <int>[],
            at: DateTime.now(),
          ),
          machines: [server],
          kept: {serverKey: psk},
        );
    expect(met.neighbours.single.endpoint, isNull);
    expect(met.listed, contains(serverKey));
    final routed = met.routed(const {}, DateTime.now());
    expect(routed.config, isNot(contains("192.168.1.1")));
    expect(routed.config, contains("Endpoint = 192.168.1.47:51842"));
  });

  test("a local address off the device's networks gives no reason", () {
    final now = DateTime.now();
    const away = FellowStatus(
      name: "server",
      address: "10.20.0.2",
      publicKey: "server=",
      direct: false,
      online: true,
      paired: true,
      endpoint: "192.168.1.20:51820",
      reachable: false,
    );
    expect(
      away.facts(
        now.subtract(const Duration(seconds: 55)).millisecondsSinceEpoch,
      ),
      ["Via home", "heard 55 s ago"],
    );
    expect(away.facts(), ["Via home"]);
    expect(away.copyWith(reachable: true).facts(now.millisecondsSinceEpoch), [
      "Via home",
      "direct to 192.168.1.20:51820 (local) not answering",
      "heard just now",
    ]);
    final paired = plan
        .sited(const IListConst(["10.0.0.5"]))
        .located(
          seen(
            candidates: {
              serverKey: ["192.168.1.20:41000"],
            },
          ),
          machines: [server],
          kept: {serverKey: psk},
        )
        .routed(const {}, now);
    FellowStatus row(Plan at) => FellowStatus.fromMessage(
      (at.message()["fellows"]! as List<Object?>).single,
    )!;
    expect(row(paired).endpoint, "203.0.113.1:40000");
    expect(row(paired).reachable, isTrue);
    final local = paired.routed(const {}, now.add(Trial.tryFor));
    expect(row(local).endpoint, "192.168.1.20:41000");
    expect(row(local).reachable, isFalse);
    expect(
      row(local.sited(const IListConst(["192.168.1.40"]))).reachable,
      isTrue,
    );
  });

  test("an address of a family the device has none of is no rung", () {
    expect(
      Ladder.of(
        ["10.0.0.5"],
        "203.0.113.1:51820",
        ["192.168.1.20:51820", "[2001:db8::20]:51820"],
      ),
      const Ladder(
        tries: IListConst(["203.0.113.1:51820", "192.168.1.20:51820"]),
        rest: "203.0.113.1:51820",
      ),
    );
    expect(
      Ladder.of(
        ["10.0.0.5", "2001:db8:7::5"],
        "203.0.113.1:51820",
        ["[2001:db8::20]:51820"],
      )!.tries,
      const IListConst(["203.0.113.1:51820", "[2001:db8::20]:51820"]),
    );
    expect(
      Ladder.carries(Ladder.addresses(["10.0.0.5"]), "[2001:db8::20]:1"),
      isFalse,
    );
    expect(Ladder.carries(const [], "[2001:db8::20]:1"), isTrue);
  });

  test("only local candidates outside the island are taken", () {
    expect(
      Ladder.accepted("10.20.0.0/24", [
        "192.168.1.20:51820",
        "10.20.0.2:51820",
        "203.0.113.4:51820",
        "[fd00::20]:51820",
        "[fe80::1]:51820",
        "192.168.1.20:0",
      ]),
      const IListConst(["192.168.1.20:51820", "[fd00::20]:51820"]),
    );
  });

  test(
    "a trial moves on every ten seconds, rests, and holds once answered",
    () {
      final start = DateTime(2026, 11, 28, 12);
      const ladder = Ladder(tries: IListConst(["a:1", "b:1"]), rest: "b:1");
      final first = Trial.step(start, 0, ladder, null)!;
      expect(first.chosen, "a:1");
      final second = Trial.step(start.add(Trial.tryFor), 0, ladder, first)!;
      expect(second.chosen, "b:1");
      final resting = Trial.step(
        start.add(Trial.tryFor * 2),
        0,
        ladder,
        second,
      )!;
      expect(resting.index, 2);
      expect(resting.chosen, "b:1");
      expect(
        Trial.step(
          start.add(Trial.tryFor * 2 + Trial.restFor),
          0,
          ladder,
          resting,
        )!.chosen,
        "a:1",
      );
      final answered = start.add(Trial.tryFor * 3).millisecondsSinceEpoch;
      expect(
        Trial.step(start.add(Trial.tryFor * 4), answered, ladder, first),
        first,
      );
    },
  );

  test("an exhausted ladder is walked once more by its backstop, then waits "
      "for an event", () {
    final start = DateTime(2026, 11, 28, 12);
    const ladder = Ladder(tries: IListConst(["a:1"]), rest: "a:1");
    Trial walk(Trial from, DateTime at, [Ladder wanted = ladder]) =>
        Trial.step(at, 0, wanted, from)!;
    final resting = walk(
      Trial.step(start, 0, ladder, null)!,
      start.add(Trial.tryFor),
    );
    expect(resting.index, 1);
    final backstop = start.add(Trial.tryFor + Trial.restFor);
    final again = walk(resting, backstop);
    expect((again.index, again.backstopped), (0, true));
    final exhausted = walk(again, backstop.add(Trial.tryFor));
    expect(exhausted.index, 1);
    expect(walk(exhausted, backstop.add(const Duration(hours: 6))), exhausted);
    const moved = Ladder(tries: IListConst(["b:1"]), rest: "b:1");
    final event = walk(exhausted, backstop.add(Trial.tryFor * 2), moved);
    expect((event.chosen, event.backstopped), ("b:1", false));
  });
  test("a machine taking part becomes a neighbour reached on its LAN", () {
    final met = plan
        .sited(const IListConst(["192.168.1.40"]))
        .located(
          seen(
            candidates: {
              serverKey: ["192.168.1.20:41000"],
            },
          ),
          machines: [server],
          kept: {serverKey: psk},
        );
    expect(met.neighbours.single.machine, isTrue);
    final routed = met.routed(const {}, DateTime.now());
    expect(routed.config, contains("Endpoint = 192.168.1.20:41000"));
    expect(routed.config, contains("ListenPort = 51842"));
    final relayed = routed.located(seen(), machines: [server]);
    expect(
      relayed.neighbours.single.candidates,
      const IListConst(["192.168.1.20:41000"]),
    );
    expect(relayed.config, contains(serverKey));
  });

  test("rows say the route, the address and the last answer", () {
    final now = DateTime.now().millisecondsSinceEpoch;
    expect(
      FellowStatus(
        name: "phone",
        address: "10.20.0.21",
        publicKey: "phone=",
        direct: true,
        online: true,
        paired: true,
        endpoint: "192.168.1.23:51820",
        heard: now,
      ).facts(),
      ["Direct", "192.168.1.23:51820 (local)", "just now"],
    );
    expect(
      const FellowStatus(
        name: "server",
        address: "10.20.0.2",
        publicKey: "server=",
        direct: false,
        online: true,
        paired: true,
        endpoint: "192.168.1.20:41000",
      ).facts(),
      ["Via home", "direct to 192.168.1.20:41000 (local) not answering"],
    );
    expect(
      const FellowStatus(
        name: "laptop",
        address: "10.20.0.23",
        publicKey: "laptop=",
        direct: false,
        online: true,
        paired: true,
      ).facts(),
      ["Via home", "no address outside home"],
    );
  });

  test("a member behind home says when home last heard from it", () {
    final now = DateTime.now();
    const laptop = FellowStatus(
      name: "laptop",
      address: "10.20.0.23",
      publicKey: "laptop=",
      direct: false,
      online: true,
      paired: true,
    );
    expect(
      laptop.facts(
        now.subtract(const Duration(seconds: 20)).millisecondsSinceEpoch,
      ),
      ["Via home", "heard 20 s ago"],
    );
    expect(
      laptop
          .copyWith(endpoint: "198.51.100.7:51830")
          .facts(now.millisecondsSinceEpoch),
      [
        "Via home",
        "direct to 198.51.100.7:51830 not answering",
        "heard just now",
      ],
    );
    final gone = laptop.facts(
      now.subtract(const Duration(minutes: 4)).millisecondsSinceEpoch,
    );
    expect(gone, hasLength(1));
    expect(
      gone.single,
      matches(RegExp(r"^Offline since (\d+ [A-Z][a-z]{2}, )?\d\d:\d\d$")),
    );
    final status = Status.fromMessage({
      "address": "10.20.0.22",
      "fellows": <Object>[],
      "homeHeard": {"laptop=": 1800000000000},
    });
    expect((status as StatusRunning).homeHeard["laptop="], 1800000000000);
  });

  test("a saved status shows at once, judged by how old its handshake is", () {
    final saved = jsonEncode({
      "address": "10.20.0.22",
      "home": true,
      "seen": true,
      "hubHeard": DateTime.now()
          .subtract(const Duration(minutes: 10))
          .millisecondsSinceEpoch,
      "fellows": <Object>[],
    });
    final status = Status.saved(saved);
    expect(status, isA<StatusRunning>());
    expect((status as StatusRunning).home, isFalse);
    expect(status.seen, isTrue);
    expect(Status.saved("not json"), const Status.stopped());
  });

  test("a link is alive for 180 s after its handshake, then silent", () {
    final now = DateTime(2026, 12, 8, 12);
    int ago(int seconds) =>
        now.subtract(Duration(seconds: seconds)).millisecondsSinceEpoch;
    expect(
      Plan.alive({"home": ago(10), "edge": ago(179), "gone": ago(180)}, now),
      {"home", "edge"}.toISet(),
    );
    expect(Plan.alive({"never": 0}, now), isEmpty);
  });

  test("a directory naming a newer roster asks for it, never an older", () {
    expect(SignedDirectoryCheck.newerRoster(Int64(5), Int64(4)), isTrue);
    expect(SignedDirectoryCheck.newerRoster(Int64(1), null), isTrue);
    expect(SignedDirectoryCheck.newerRoster(Int64(4), Int64(4)), isFalse);
    expect(SignedDirectoryCheck.newerRoster(Int64(3), Int64(4)), isFalse);
  });

  group("a neighbour that never answers, on a tunnel that pushes", () {
    late DateTime now;
    late Scope scope;
    Plan start() => plan
        .sited(const IListConst(["10.0.0.5"]))
        .located(
          seen(
            candidates: {
              serverKey: ["192.168.1.20:41000"],
            },
          ),
          machines: [server],
          kept: {serverKey: psk},
        )
        .routed(const {}, now);
    Trial trial() => scope.read(follow.plan)!.neighbours.single.trial!;

    Future<void> after(WidgetTester tester, Duration wait) async {
      now = now.add(wait);
      await tester.pump(wait);
    }

    setUp(() {
      IslandTunnel.platform = _Pushing();
      FlutterSecureStorage.setMockInitialValues({});
    });

    void made() {
      now = DateTime(2026, 12, 8, 12);
      final fixed = start();
      scope = Scope(
        overrides: {
          MappingStoreOverride(
            from: follow.wallClock,
            to: Store<DateTime Function()>.accum(
              (_) =>
                  () => now,
              debugLabel: "testClock",
            ),
          ),
          MappingStoreOverride(
            from: follow.plan,
            to: Store<Plan?>.accum((ctx) {
              ctx
                ..on(follow.ladderDue, (due) async* {
                  yield follow.routedWhenDue(
                    ctx.current,
                    due,
                    ctx.read(follow.wallClock)(),
                  );
                })
                ..on(follow.handshakesRead, (read) async* {
                  yield ctx.current?.routed(read, ctx.read(follow.wallClock)());
                });
              return fixed;
            }, debugLabel: "testPlan"),
          ),
        },
      )..read(linkSampler);
    }

    testWidgets("walks every rung, is walked once more by its backstop, "
        "then waits for an event", (tester) async {
      made();
      scope
        ..read(follow.active)
        ..read(follow.ladderClock);
      follow.activeSet(scope, true);
      await tester.pump();
      expect(scope.read(linkSampler), isTrue);
      expect(trial().index, 0);
      await after(tester, Trial.tryFor);
      expect(trial().chosen, "192.168.1.20:41000");
      await after(tester, Trial.tryFor);
      expect(trial().index, 2);
      await after(tester, Trial.restFor);
      expect((trial().index, trial().backstopped), (0, true));
      await after(tester, Trial.tryFor);
      await after(tester, Trial.tryFor);
      final resting = trial();
      expect(resting.index, 2);
      await after(tester, const Duration(hours: 6));
      expect(trial(), resting);
      scope.dispose();
    });

    testWidgets("a deadline that fires before the wall clock reaches it "
        "still moves the ladder", (tester) async {
      made();
      scope
        ..read(follow.active)
        ..read(follow.ladderClock);
      follow.activeSet(scope, true);
      await tester.pump();
      now = now.add(Trial.tryFor - const Duration(milliseconds: 1));
      await tester.pump(Trial.tryFor);
      expect(trial().index, 1);
      now = now.add(Trial.tryFor);
      await tester.pump(Trial.tryFor + const Duration(milliseconds: 1));
      expect(trial().index, 2);
      scope.dispose();
    });

    testWidgets("an answer or switching off cancels what was due", (
      tester,
    ) async {
      made();
      scope
        ..read(follow.active)
        ..read(follow.ladderClock);
      follow.activeSet(scope, true);
      await tester.pump();
      follow.handshakesRead(scope, {serverKey: now.millisecondsSinceEpoch});
      await tester.pump();
      final answered = trial();
      await after(tester, const Duration(seconds: 170));
      expect(trial(), answered);
      follow.activeSet(scope, false);
      await after(tester, const Duration(hours: 1));
      expect(trial(), answered);
      scope.dispose();
    });
  });
}

final class _Pushing implements TunnelPlatform, TunnelSystem, TunnelEvents {
  @override
  Future<bool> pushes() async => true;

  // A watch that stays open: one that ended would send the app back to
  // reading the tunnel.
  @override
  Stream<TunnelEvent> events() => StreamController<TunnelEvent>().stream;

  @override
  Future<TunnelState?> state() async => TunnelState.connected;

  @override
  Future<bool> wanted() async => true;

  @override
  Future<void> log(String category, String message, {bool error = false}) =>
      Future.value();

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
