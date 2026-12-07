import "dart:async";

import "package:caffeine/caffeine.dart";
import "package:island/follow/follower.dart";
import "package:island/gen/island/v1/island.pb.dart";
import "package:island/island/model/held.dart";
import "package:island/logs/model/shipped.dart";
import "package:island/logs/shipper.dart";

const logDrainHeard = Event<LogDrain>(debugLabel: "logDrainHeard");
const logDrainAsked = Event<void>(debugLabel: "logDrainAsked");
const shippingDue = Event<void>(debugLabel: "shippingDue");

final logDrain = Store<LogDrain?>.accum((ctx) {
  ctx
    ..on(logDrainAsked, (_) async* {
      yield await keeper(ctx).logDrain();
    }, concurrency: Concurrency.drop)
    ..on(logDrainHeard, (heard) async* {
      if (heard != ctx.current) {
        await keeper(ctx).keepLogDrain(heard);
        yield heard;
      }
    }, concurrency: Concurrency.queue);
  logDrainAsked(ctx);
  return null;
}, debugLabel: "logDrain");

final logShipping = Store<String?>.accum((ctx) {
  final timer = Timer.periodic(
    const Duration(minutes: 1),
    (_) => shippingDue(ctx),
  );
  final first = Timer(const Duration(seconds: 10), () => shippingDue(ctx));
  ctx
    ..read(held)
    ..read(ownKey)
    ..read(logDrain)
    ..on(ctx.dispose, (_) async* {
      timer.cancel();
      first.cancel();
    })
    ..on(shippingDue, (_) async* {
      final drain = ctx.read(logDrain);
      final own = ctx.read(ownKey);
      if (drain == null || own == null || !ctx.read(active)) {
        return;
      }
      if (ctx.read(held) case HeldMember(:final privateKey)) {
        try {
          final shipper = Shipper(tunnel(ctx), own, privateKey);
          final log = await tunnel(ctx).readLog();
          final kept = await keeper(ctx).shipped();
          final unsent = Shipped.unsent(log, kept);
          await Shipped.batches(unsent).fold<Future<Shipped?>>(
            Future.value(kept),
            (previous, batch) async {
              final before = await previous;
              await shipper.ship(drain, batch);
              final after = Shipped.through(batch, before);
              if (after != null) {
                await keeper(ctx).keepShipped(after);
              }
              return after;
            },
          );
          yield null;
        } on Object catch (error) {
          yield described(error);
        }
      }
    }, concurrency: Concurrency.drop);
  return null;
}, debugLabel: "logShipping");
