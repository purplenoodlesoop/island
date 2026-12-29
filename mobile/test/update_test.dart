import "dart:io";

import "package:caffeine/caffeine.dart";
import "package:fast_immutable_collections/fast_immutable_collections.dart";
import "package:flutter/services.dart";
import "package:flutter_test/flutter_test.dart";
import "package:island/follow/follower.dart";
import "package:island/follow/local.dart";
import "package:island/island/model/status.dart";
import "package:island/island/store/extension.dart";
import "package:island/island/store/following.dart";
import "package:island/island/store/sampler.dart";
import "package:island/join/model/joining.dart";
import "package:island/join/store/joining.dart";
import "package:island/members/store/proposal.dart";
import "package:island/update/store/calm.dart";
import "package:island/update/store/updating.dart";
import "package:island_tunnel/island_tunnel.dart";
import "package:molt/molt.dart";

final _statusSet = Event<Status>();
final _tunnelSet = Event<TunnelState>();

const _on = StatusRunning(
  address: "10.20.0.20",
  hub: "203.0.113.1",
  home: true,
);

class _Mac {
  _Mac() : now = DateTime(2030), idle = 3600, installs = 0 {
    const channel = MethodChannel("molt");
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          ..setMockMethodCallHandler(
            channel,
            (call) async => switch (call.method) {
              "idle" => idle,
              "install" => ++installs > 0,
              _ => throw MissingPluginException(),
            },
          );
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    scope = Scope(
      overrides: {
        wallClock.overrideWith(
          Store.accum(
            (_) =>
                () => now,
          ),
        ),
        following.overrideWith(
          Store.accum((ctx) {
            ctx.on(_statusSet).set((status) => status);
            return _on;
          }),
        ),
        system.overrideWith(
          Store.accum((ctx) {
            ctx.on(_tunnelSet).set((state) => state);
            return TunnelState.connected;
          }),
        ),
        systemExtension.overrideWith(Store.accum((_) => null)),
        joining.overrideWith(Store.accum((_) => const Joining.idle())),
        actionRunning.overrideWith(Store.accum((_) => false)),
        ...onAMac,
      },
    )..read(calmSince);
    addTearDown(scope.dispose);
  }

  late final Scope scope;
  DateTime now;
  double idle;
  int installs;

  void later(Duration time) => now = now.add(time);

  Future<bool> get unattended => scope.read(updateUnattended)();

  Future<bool> install() =>
      scope.read(updateInstaller).install(Uint8List(0), File("release"));
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const calm = Duration(minutes: 3);

  final disturbances = <String, void Function(Scope)>{
    "the network changes": (scope) =>
        networkChanged(scope, const IListConst(["192.168.7.21"])),
    "the Mac wakes": deviceWoke.call,
    "home is reached elsewhere": (scope) =>
        _statusSet(scope, _on.copyWith(hub: "192.168.7.2")),
    "home falls silent": (scope) =>
        _statusSet(scope, _on.copyWith(home: false)),
    "the tunnel goes down": (scope) =>
        _tunnelSet(scope, TunnelState.disconnected),
  };

  for (final MapEntry(key: what, value: happens) in disturbances.entries) {
    test("no update comes unasked shortly after $what", () async {
      final mac = _Mac()..later(calm);
      expect(await mac.unattended, isTrue);

      happens(mac.scope);
      await pumpEventQueue();
      expect(await mac.unattended, isFalse);
      expect(await mac.install(), isFalse);
      expect(mac.installs, 0);

      mac.later(calm);
      expect(await mac.unattended, isTrue);
      expect(await mac.install(), isTrue);
    });
  }

  test("no update comes while the connection is turned on, however long it "
      "takes", () async {
    final mac = _Mac();
    _statusSet(mac.scope, const Status.working("Connecting…"));
    await pumpEventQueue();
    mac.later(const Duration(hours: 1));
    expect(await mac.unattended, isFalse);
  });

  test("handshakes and fresh keys do not hold an update back", () async {
    final mac = _Mac()..later(calm);
    _statusSet(mac.scope, _on.copyWith(hubHeard: 7, edgeHeard: 9));
    await pumpEventQueue();
    expect(await mac.unattended, isTrue);
  });

  test("somebody who comes back during the download is not interrupted, but "
      "one who tapped need not be away", () async {
    final mac = _Mac()
      ..scope.read(tapped)
      ..later(calm)
      ..idle = 1;
    expect(await mac.install(), isFalse);
    updateTapped(mac.scope);
    await pumpEventQueue();
    expect(await mac.install(), isTrue);
  });
}
