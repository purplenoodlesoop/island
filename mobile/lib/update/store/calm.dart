import "dart:async";

import "package:caffeine/caffeine.dart";
import "package:island/follow/follower.dart";
import "package:island/follow/keys.dart";
import "package:island/follow/local.dart";
import "package:island/island/model/plan.dart";
import "package:island/island/model/status.dart";
import "package:island/island/store/extension.dart";
import "package:island/island/store/following.dart";
import "package:island/island/store/sampler.dart";
import "package:island/join/model/joining.dart";
import "package:island/join/store/joining.dart";
import "package:island/members/store/proposal.dart";
import "package:island/update/model/way.dart";

final way = Store<Way>.derive(
  (ctx) => Way.of(
    following(ctx),
    tunnel: system(ctx),
    extension: systemExtension(ctx)?.phase,
  ),
);

/// The same for the service of the tunnel on Android, which may run for days
/// with no app beside it and is told of its own state by nobody.
final wayInService = Store<Way>.derive(
  (ctx) => Way.of(switch (plan(ctx)) {
    final Plan now => Status.fromMessage(
      now.message(
        failure: applied(ctx).failure,
        pairing: pairing(ctx),
        restart: restart(ctx),
      ),
    ),
    null => const Status.stopped(),
  }),
);

final _busy = Store<bool>.derive(
  (ctx) =>
      way(ctx).moving || joining(ctx) is JoiningWorking || actionRunning(ctx),
);

/// Whether replacing the app now cuts nothing short, unasked and after a tap.
/// A connection that has been down for as long counts as calm: the next version
/// may mend it.
final calm = const Duration(minutes: 2).ofCalm;
final calmForTap = const Duration(seconds: 10).ofCalm;

extension Calm on Duration {
  /// True once nothing has happened for so long to the way, the network or the
  /// device's sleep, and false from the next time that something does.
  Store<bool> get ofCalm {
    final passed = Event<void>();
    return Store.accum((ctx) {
      Timer? waiting;
      bool startOver() {
        waiting?.cancel();
        waiting = ctx.read(_busy) ? null : Timer(this, () => passed(ctx));
        return false;
      }

      for (final source in <Source<Object?>>[
        way,
        _busy,
        networkChanged,
        deviceWoke,
      ]) {
        ctx.on(source).set((_) => startOver());
      }
      ctx
        ..on(passed).set((_) => true)
        ..on(ctx.dispose).run((_) => waiting?.cancel());
      return startOver();
    });
  }
}
