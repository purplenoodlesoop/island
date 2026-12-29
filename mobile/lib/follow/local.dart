import "dart:async";
import "dart:io";

import "package:caffeine/caffeine.dart";
import "package:fast_immutable_collections/fast_immutable_collections.dart";
import "package:island/follow/follower.dart";
import "package:island/gen/island/v1/island.pb.dart";
import "package:island/island/edge.dart";
import "package:island/island/model/ladder.dart";
import "package:island/island/model/plan.dart";

final localsRead = Event<IList<String>>();
final networkChanged = Event<IList<String>>();
final homeDirectoryHeard = Event<SignedDirectory>();
final homeDirectoryDue = Event<void>();
final homeDirectoryOutcome = Event<String?>();

final homeDirectory = Store<String?>.accum((ctx) {
  StreamSubscription<SignedDirectory>? listening;
  Timer? liveness;
  void close() {
    liveness?.cancel();
    unawaited(listening?.cancel());
    listening = null;
  }

  void listened() {
    liveness?.cancel();
    // Stream liveness: home's directory stream speaks at least every 20 s,
    // so a minute without a word means home is gone and the stream is opened
    // again.
    liveness = Timer(const Duration(minutes: 1), () => homeDirectoryDue(ctx));
  }

  ctx
    ..on(ctx.dispose).run((_) => close())
    ..on(active).run((on) {
      if (!on) {
        close();
      }
    })
    ..on(approved).run((yes) {
      if (yes && listening == null) {
        homeDirectoryDue(ctx);
      }
    })
    ..on(homeDirectoryOutcome).set((outcome) => outcome)
    ..on(homeDirectoryDue).restart((_) async* {
      final at = ctx.read(deployment);
      final current = ctx.read(plan);
      if (!ctx.read(active) ||
          !ctx.read(approved) ||
          at == null ||
          current == null) {
        return;
      }
      close();
      listened();
      final IList<String> offered;
      try {
        final own = [
          for (final face in await NetworkInterface.list())
            for (final address in face.addresses) address.address,
        ].toIList();
        localsRead(ctx, own);
        final port = await tunnel(ctx).listenPort() ?? current.listenPort;
        offered = Ladder.accepted(at.subnet, [
          for (final address in own) ?Plan.endpointFrom(address, port),
        ]);
      } on Object catch (error) {
        yield (_) => described(error);
        return;
      }
      listening = Edge.watchDirectory(at, offered, current.start).listen(
        (directory) {
          listened();
          homeDirectoryHeard(ctx, directory);
          ctx.fire(homeDirectoryOutcome, null);
        },
        onError: (Object error) =>
            ctx.fire(homeDirectoryOutcome, described(error)),
        cancelOnError: true,
      );
    });
  return null;
});
