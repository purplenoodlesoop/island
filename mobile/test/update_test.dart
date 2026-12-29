import "dart:io";

import "package:caffeine/caffeine.dart";
import "package:fast_immutable_collections/fast_immutable_collections.dart";
import "package:flutter/services.dart";
import "package:flutter_test/flutter_test.dart";
import "package:island/follow/local.dart";
import "package:island/island/model/status.dart";
import "package:island/island/store/extension.dart";
import "package:island/island/store/following.dart";
import "package:island/island/store/sampler.dart";
import "package:island/join/model/joining.dart";
import "package:island/join/store/joining.dart";
import "package:island/members/store/proposal.dart";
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
  _Mac() : idle = 3600, installs = 0 {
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
        update.overrideWith(Store.accum((_) => const Update.current())),
        ...onAMac,
      },
    );
    scope
      ..read(updateFree)
      ..read(updateInstaller);
    addTearDown(scope.dispose);
  }

  late final Scope scope;
  double idle;
  int installs;

  bool get free => scope.read(updateFree);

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
    testWidgets("no update comes unasked shortly after $what", (tester) async {
      final mac = _Mac();
      await tester.pump(calm);
      expect(mac.free, isTrue);

      happens(mac.scope);
      await tester.pump(const Duration(minutes: 1));
      expect(mac.free, isFalse);
      expect(await mac.install(), isFalse);
      expect(mac.installs, 0);

      await tester.pump(calm);
      expect(mac.free, isTrue);
      expect(await mac.install(), isTrue);
    });
  }

  testWidgets("no update comes while the connection is turned on, however long "
      "it takes", (tester) async {
    final mac = _Mac();
    _statusSet(mac.scope, const Status.working("Connecting…"));
    await tester.pump(const Duration(hours: 1));
    expect(mac.free, isFalse);
  });

  testWidgets("a tunnel that does not come up holds an update back only for as "
      "long as it is tried", (tester) async {
    final mac = _Mac();
    for (var attempt = 1; attempt < 4; attempt++) {
      _statusSet(mac.scope, _on.copyWith(starting: true, attempt: attempt));
      await tester.pump(const Duration(minutes: 1));
      expect(mac.free, isFalse);
    }
    await tester.pump(calm);
    expect(mac.free, isTrue);
  });

  testWidgets("handshakes and fresh keys do not hold an update back", (
    tester,
  ) async {
    final mac = _Mac();
    await tester.pump(calm);
    _statusSet(mac.scope, _on.copyWith(hubHeard: 7, edgeHeard: 9));
    await tester.pump();
    expect(mac.free, isTrue);
  });

  testWidgets("somebody who comes back during the download is not interrupted, "
      "but one who tapped need not be away", (tester) async {
    final mac = _Mac()
      ..scope.read(tapped)
      ..idle = 1;
    await tester.pump(calm);
    expect(await mac.install(), isFalse);
    updateTapped(mac.scope);
    await tester.pump();
    expect(await mac.install(), isTrue);
  });

  testWidgets("who tapped while the connection moves waits until it is calm, "
      "and not for ever", (tester) async {
    final mac = _Mac()..scope.read(tapped);
    updateTapped(mac.scope);
    await tester.pump();
    final soon = mac.install();
    await tester.pump(const Duration(seconds: 9));
    expect(mac.installs, 0);
    await tester.pump(const Duration(seconds: 1));
    expect(await soon, isTrue);

    _statusSet(mac.scope, const Status.working("Connecting…"));
    await tester.pump();
    final never = mac.install();
    await tester.pump(const Duration(minutes: 2));
    expect(await never, isFalse);
  });
}
