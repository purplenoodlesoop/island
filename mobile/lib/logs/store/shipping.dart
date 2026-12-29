import "dart:async";

import "package:caffeine/caffeine.dart";
import "package:island/follow/follower.dart";
import "package:island/gen/island/v1/island.pb.dart";
import "package:island/island/model/held.dart";
import "package:island/island/store/sampler.dart";
import "package:island/logs/model/shipped.dart";
import "package:island/logs/shipper.dart";

final logDrainHeard = Event<LogDrain>();
final logDrainAsked = Event<void>();
final shippingDue = Event<void>();

final logDrain = Store<LogDrain?>.accum((ctx) {
  ctx
    ..on(logDrainAsked).drop((_) async* {
      final awaited = await keeper(ctx).logDrain();
      yield (_) => awaited;
    })
    ..on(logDrainHeard).queue((heard) async* {
      if (heard != ctx.current) {
        await keeper(ctx).keepLogDrain(heard);
        yield (_) => heard;
      }
    });
  logDrainAsked(ctx);
  return null;
});

final logShipping = Store<String?>.accum((ctx) {
  Timer? burst;
  Timer? backstop;
  var retried = false;
  void failed() {
    if (backstop != null || retried) {
      return;
    }
    // The log chain's one backstop: a failed send goes again on the next
    // network event or line written, and only if none comes, once after a
    // minute.
    backstop = Timer(Shipped.backstop, () {
      backstop = null;
      retried = true;
      shippingDue(ctx);
    });
  }

  void sent() {
    backstop?.cancel();
    backstop = null;
    retried = false;
  }

  void due() {
    burst?.cancel();
    burst = null;
    shippingDue(ctx);
  }

  ctx
    ..read(held)
    ..read(ownKey)
    ..read(logDrain)
    ..on(ctx.dispose).run((_) {
      burst?.cancel();
      backstop?.cancel();
    })
    ..on(logWritten).run((_) {
      burst?.cancel();
      // A burst of lines goes in one send, a moment after its last line.
      burst = Timer(Shipped.burstFor, due);
    })
    ..on(logDrain).run((drain) {
      if (drain != null) {
        due();
      }
    })
    ..on(shippingDue).drop((_) async* {
      final drain = ctx.read(logDrain);
      final own = ctx.read(ownKey);
      if (drain == null || own == null || !ctx.read(active)) {
        return;
      }
      if (ctx.read(held) case HeldMember(:final privateKey)) {
        try {
          final shipper = Shipper(tunnel(ctx), own, privateKey);
          final kept = await keeper(ctx).shipped();
          final log = await tunnel(ctx).readLog(since: kept?.from);
          final batches = await Shipped.pending(log, kept);
          await batches.fold<Future<Shipped?>>(Future.value(kept), (
            previous,
            batch,
          ) async {
            final before = await previous;
            await shipper.ship(drain, batch);
            final after = Shipped.through(batch, before);
            if (after != null) {
              await keeper(ctx).keepShipped(after);
            }
            return after;
          });
          sent();
          if (ctx.current != null) {
            note(ctx, "follow", "logs reach home");
          }
          yield (_) => null;
        } on Object catch (error) {
          failed();
          final reason = described(error);
          if (reason != ctx.current) {
            note(ctx, "follow", "logs could not be sent: $reason", error: true);
          }
          yield (_) => reason;
        }
      }
    });
  return "not yet sent";
});
