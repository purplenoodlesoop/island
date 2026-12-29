import "dart:async";
import "dart:math";

import "package:caffeine/caffeine.dart";
import "package:island/follow/follower.dart";
import "package:island_tunnel/island_tunnel.dart";

final deviceWoke = Event<void>();
final logWritten = Event<void>();
final systemRead = Event<({TunnelState? state})>();
final sampleAsked = Event<void>();
final _watchDue = Event<void>();

/// The tunnel, which says itself what changes: its state, its links, a wake and
/// its log. It is read once when somebody begins to follow it and each time
/// that the watch is opened, for what changed while nobody listened.
final linkSampler = Store<void>.accum((ctx) {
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

  StreamSubscription<TunnelEvent>? events;
  Timer? again;
  var failures = 0;
  void watch() {
    var isHeard = false;
    events = tunnel(ctx).events().listen(
      (event) {
        isHeard = true;
        pushed(event);
      },
      onDone: () {
        // The Linux helper restarted, or is not there yet: the watch is opened
        // again after a wait that grows for as long as nothing is heard.
        failures = isHeard ? 0 : failures + 1;
        final wait = Duration(seconds: min(5 << min(failures, 4), 60));
        again = Timer(wait, () => _watchDue(ctx));
      },
    );
  }

  ctx
    ..on(ctx.dispose).parallel((_) async* {
      again?.cancel();
      await events?.cancel();
    })
    ..on(active).run((_) {
      first = true;
      sampleAsked(ctx);
    })
    ..on(_watchDue).run((_) {
      watch();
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
    });
  watch();
});
