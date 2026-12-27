import "dart:async";

import "package:caffeine/caffeine.dart";
import "package:island/follow/follower.dart";
import "package:island_tunnel/island_tunnel.dart";

final deviceWoke = Event<void>();
final logWritten = Event<void>();
final systemRead = Event<({TunnelState? state})>();
final sampleAsked = Event<void>();
final pushesRead = Event<bool>();

final linkSampler = Store<bool>.accum((ctx) {
  var heard = <String, int>{};
  var first = true;
  var stateRead = false;
  TunnelState? state;
  String? running;
  String? failed;
  Future<void> sample() async {
    final now = await tunnel(ctx).state();
    if (!stateRead || now != state) {
      stateRead = true;
      state = now;
      systemRead(ctx, (state: now));
    }
    if (!ctx.read(active)) {
      return;
    }
    switch (await tunnel(ctx).handshakes()) {
      case final Map<String, int> read:
        heard = Map.of(read);
        handshakesRead(ctx, read);
      case null:
        handshakesMissed(ctx);
    }
    final digest = await tunnel(ctx).running();
    if (first || digest != running) {
      first = false;
      running = digest;
      tunnelRead(ctx, (digest: digest));
    }
  }

  void pushed(TunnelEvent event) {
    switch (event) {
      case TunnelStateChanged(state: final now):
        stateRead = true;
        state = now;
        systemRead(ctx, (state: now));
        sampleAsked(ctx);
      case LinkChanged(:final publicKey, :final handshake):
        heard = {...heard, publicKey: handshake};
        handshakesRead(ctx, Map.unmodifiable(heard));
      case LinkUnanswered(:final publicKey):
        fellowUnanswered(ctx, publicKey);
      case DeviceWoke():
        deviceWoke(ctx);
      case LogWritten():
        logWritten(ctx);
    }
  }

  // Clock 1 of docs/reactive.md, reading WireGuard: until this platform's
  // tunnel pushes its own state and transitions on island/events, this is the
  // one place the app reads it, passing on only what changed. It stops the
  // moment the platform answers that it pushes, and runs again only when a
  // watch ends (the Linux helper restarted), until pushes answers true again.
  Timer? sampling;
  void reading() => sampling ??= Timer.periodic(
    const Duration(seconds: 5),
    (_) => sampleAsked(ctx),
  );
  reading();
  var rewatch = false;
  StreamSubscription<TunnelEvent>? events;
  ctx
    ..on(ctx.dispose).parallel((_) async* {
      sampling?.cancel();
      await events?.cancel();
    })
    ..on(active).run((_) {
      first = true;
      sampleAsked(ctx);
    })
    ..on(sampleAsked).drop((_) async* {
      try {
        await sample();
        failed = null;
      } on Object catch (error) {
        if (described(error) != failed) {
          failed = described(error);
          note(ctx, "follow", "reading the tunnel: $failed");
        }
      }
      if (rewatch && await tunnel(ctx).pushes()) {
        rewatch = false;
        pushesRead(ctx, true);
      }
    })
    ..on(pushesRead).parallel((pushes) async* {
      if (pushes) {
        sampling?.cancel();
        sampling = null;
        await events?.cancel();
        events = tunnel(ctx).events().listen(
          pushed,
          onDone: () {
            events = null;
            rewatch = true;
            reading();
            // The first read comes with the sampler's next tick, never at
            // once, so a watch that ends as it opens is retried every five
            // seconds rather than in a loop.
            pushesRead(ctx, false);
          },
        );
      }
      yield (_) => pushes;
    });
  unawaited(tunnel(ctx).pushes().then((pushes) => pushesRead(ctx, pushes)));
  return false;
});
