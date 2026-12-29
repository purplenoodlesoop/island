import "dart:async";

import "package:caffeine/caffeine.dart";
import "package:fast_immutable_collections/fast_immutable_collections.dart";
import "package:grpc/grpc.dart";
import "package:grpc/grpc_connection_interface.dart" show ClientChannelBase;
import "package:island/follow/follower.dart";
import "package:island/follow/keys.dart";
import "package:island/follow/local.dart";
import "package:island/follow/model/rotation.dart";
import "package:island/follow/wake.dart";
import "package:island/gen/island/v1/island.pbgrpc.dart";
import "package:island/island/edge.dart";
import "package:island/island/model/deployment.dart";
import "package:island/island/model/held.dart";

/// The channel the members stream opens to the edge; a test gives its own.
final edgeChannel = Store<ClientChannelBase Function(Deployment)>.accum(
  (_) => Edge.island,
);

final streams = Store<void>.accum((ctx) {
  final subscriptions = <StreamSubscription<Object>>[];
  ClientChannelBase? channel;
  ResponseStream<WatchMembersResponse>? call;
  Timer? backstop;
  var broken = false;
  // The backstop has fired and its reopen has heard nothing yet: the next
  // break waits for an event, never for another backstop.
  var spent = false;
  void close() {
    backstop?.cancel();
    backstop = null;
    unawaited(call?.cancel());
    call = null;
    for (final subscription in subscriptions) {
      unawaited(subscription.cancel());
    }
    subscriptions.clear();
    unawaited(channel?.terminate());
    channel = null;
  }

  void open(Deployment at) {
    close();
    broken = false;
    final kept = ctx.read(held);
    if (!ctx.read(active) || kept is! HeldMember) {
      return;
    }
    final opened = ctx.read(edgeChannel)(at);
    channel = opened;
    final client = Edge.client(opened, kept.edgeBase);
    void again(Object _) {
      if (broken) {
        return;
      }
      broken = true;
      if (spent) {
        return;
      }
      // The edge stream's one backstop: a broken stream is opened again on
      // the next network event, rejoin or edge link coming alive, and only
      // if none comes, once after a minute.
      backstop = Timer(Rotation.backstop, () {
        spent = true;
        open(at);
      });
    }

    final watching = client.watchMembers(WatchMembersRequest());
    call = watching;
    subscriptions
      ..add(
        opened.onConnectionStateChanged.listen((state) {
          if (state == ConnectionState.idle ||
              state == ConnectionState.transientFailure) {
            again(state);
          }
        }),
      )
      ..add(
        watching.listen(
          (response) {
            spent = false;
            if (response.hasDirectory()) {
              directoryHeard(ctx, response.directory);
            }
            if (response.hasRoster()) {
              edgeRosterHeard(ctx, response.roster);
            }
            neighboursMet(ctx, response.neighbours.toIList());
            doorsHeard(
              ctx,
              {for (final door in response.doors) door.publicKey: door.port}
                  .lock,
            );
            if (response.offers.isNotEmpty) {
              pairsOffered(ctx, response.offers.toIList());
            }
          },
          onError: again,
          onDone: () => again(0),
        ),
      );
  }

  void reopen() {
    spent = false;
    if (ctx.read(deployment) case final Deployment at) {
      open(at);
    }
  }

  void reopenBroken() {
    if (broken || channel == null) {
      reopen();
    }
  }

  ctx
    ..on(deployment).run((_) => reopen())
    ..on(held).run((_) => reopen())
    ..on(active).run((on) => on ? reopen() : close())
    ..on(networkChanged).run((_) => reopen())
    ..on(edgeRejoined).run((_) => reopenBroken())
    ..on(links).run((alive) {
      if (ctx.read(plan) case final current?
          when alive.contains(current.edge.publicKey)) {
        reopenBroken();
      }
    })
    ..on(ctx.dispose).run((_) => close());
  reopen();
});
