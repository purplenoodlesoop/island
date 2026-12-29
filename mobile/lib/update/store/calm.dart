import "package:caffeine/caffeine.dart";
import "package:island/follow/follower.dart";
import "package:island/follow/local.dart";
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

/// Since when nothing has happened to the way, the network or the device's
/// sleep.
final calmSince = Store<DateTime>.accum((ctx) {
  DateTime now() => ctx.read(wallClock)();
  ctx
    ..on(way).set((_) => now())
    ..on(networkChanged).set((_) => now())
    ..on(deviceWoke).set((_) => now());
  return now();
});

extension Calm on StoreAcc<Object?> {
  /// Whether replacing the app now cuts nothing short. A connection that has
  /// been down for as long counts as calm: the next version may mend it.
  bool calmFor(Duration time) =>
      !read(way).moving &&
      read(joining) is! JoiningWorking &&
      !read(actionRunning) &&
      read(wallClock)().difference(read(calmSince)) >= time;
}
