import "dart:async";

import "package:caffeine/caffeine.dart";
import "package:fast_immutable_collections/fast_immutable_collections.dart";
import "package:flutter_test/flutter_test.dart";
import "package:island/follow/follower.dart";
import "package:island/island/model/plan.dart";
import "package:island/island/model/status.dart";
import "package:island/island/store/sampler.dart";
import "package:island_tunnel/island_tunnel.dart";

const _laptop = "laptop=";
const _psk = "bYX56xPXN4RGNAWG9Y2MU5qsTUhEB5pEozDvEMDbPao=";

/// Home and a neighbour, which is reached directly once it has answered.
const _plan = Plan(
  privateKey: "private=",
  address: "10.20.0.22",
  prefix: 24,
  dns: "10.20.0.1",
  hub: Side(
    publicKey: "hub=",
    presharedKey: _psk,
    allowedIps: IListConst(["10.20.0.0/24"]),
  ),
  edge: Side(
    publicKey: "edge=",
    presharedKey: _psk,
    allowedIps: IListConst(["10.20.0.3/32"]),
  ),
  neighbours: IListConst([
    Fellow(
      name: "laptop",
      address: "10.20.0.30",
      publicKey: _laptop,
      presharedKey: _psk,
    ),
  ]),
  listed: ISetConst({_laptop}),
  listedFresh: true,
);

/// A Mac's tunnel: it takes a moment for all that it does, and says what
/// becomes of it.
final class _Tunnel implements TunnelPlatform, TunnelSystem, TunnelEvents {
  static const _moment = Duration(milliseconds: 20);

  final _pushes = StreamController<TunnelEvent>.broadcast();
  var _state = TunnelState.disconnected;
  String? _runs;
  var _handshake = 0;
  final lines = <String>[];

  void _becomes(TunnelState state, {String? runs}) {
    _state = state;
    _runs = runs;
    _handshake = 0;
    _pushes.add(TunnelStateChanged(state));
  }

  void isAnswered() {
    _handshake = 1;
    _pushes.add(const LinkChanged(_laptop, 1));
  }

  /// Something else ends it, as another VPN or System Settings does.
  void isEnded() {
    _becomes(TunnelState.disconnecting);
    unawaited(
      Future.delayed(_moment, () {
        if (_state == TunnelState.disconnecting) {
          _becomes(TunnelState.disconnected);
        }
      }),
    );
  }

  @override
  Future<bool> applyChosen(String config, {String? edge}) async {
    await Future<void>.delayed(_moment);
    if (_state == TunnelState.connected) {
      _runs = config.digest;
    } else if (_state != TunnelState.connecting) {
      _becomes(TunnelState.connecting);
      unawaited(
        Future.delayed(
          _moment * 2,
          () => _becomes(TunnelState.connected, runs: config.digest),
        ),
      );
    }
    return true;
  }

  @override
  Stream<TunnelEvent> events() => _pushes.stream;

  @override
  Future<bool> wanted() async => true;

  @override
  Future<TunnelState?> state() async => _state;

  @override
  Future<String?> running() async => _runs;

  @override
  Future<String?> lastError() async => null;

  @override
  Future<void> down() async => _becomes(TunnelState.disconnected);

  @override
  Future<Map<String, int>> handshakes() async => {
    if (_state == TunnelState.connected) _laptop: _handshake,
  };

  @override
  Future<void> log(
    String category,
    String message, {
    bool error = false,
  }) async => lines.add(message);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  late _Tunnel tunnel;
  late Scope scope;

  Future<void> begin(WidgetTester tester) async {
    IslandTunnel.platform = tunnel = _Tunnel();
    scope =
        Scope(
            overrides: {
              plan.overrideWith(
                Store.accum((ctx) {
                  ctx
                      .on(handshakesRead)
                      .set(
                        (heard) => ctx.current?.copyWith(
                          direct: {if (heard[_laptop] != 0) _laptop}.lock,
                        ),
                      );
                  return _plan;
                }),
              ),
            },
          )
          ..read(linkSampler)
          ..read(applied);
    activeSet(scope, true);
    await tester.pump(const Duration(seconds: 5));
  }

  testWidgets("a tunnel that something ended and that came back is no longer "
      "starting", (tester) async {
    await begin(tester);
    expect(scope.read(restart), noRestart);

    tunnel.isAnswered();
    await tester.pump(const Duration(seconds: 5));
    expect(scope.read(plan)!.direct, isNotEmpty);
    tunnel.isEnded();
    await tester.pump(const Duration(milliseconds: 10));
    expect(scope.read(restart).starting, isTrue);
    await tester.pump(const Duration(seconds: 30));
    expect(tunnel._state, TunnelState.connected);
    expect(scope.read(restart), noRestart, reason: tunnel.lines.join("\n"));
    scope.dispose();
    await tester.pump(const Duration(hours: 1));
  });
}
