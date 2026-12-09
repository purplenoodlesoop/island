import "dart:async";

import "package:caffeine/caffeine.dart";
import "package:collection/collection.dart";
import "package:crypto/crypto.dart";
import "package:fast_immutable_collections/fast_immutable_collections.dart";
import "package:grpc/grpc.dart";
import "package:island/follow/follower.dart";
import "package:island/follow/local.dart";
import "package:island/follow/model/rotation.dart";
import "package:island/follow/pairer.dart";
import "package:island/follow/rotator.dart";
import "package:island/follow/wake.dart";
import "package:island/gen/island/v1/island.pb.dart";
import "package:island/island/model/deployment.dart";
import "package:island/island/model/held.dart";
import "package:island/island/model/keys.dart";
import "package:island/island/model/plan.dart";

const pairsOffered = Event<IList<PairOffer>>(debugLabel: "pairsOffered");
const rotationDue = Event<void>(debugLabel: "rotationDue");
const pairingDue = Event<void>(debugLabel: "pairingDue");
const fellowPairingDue = Event<String>(debugLabel: "fellowPairingDue");
const homePairingDue = Event<void>(debugLabel: "homePairingDue");

typedef HomePairing = Future<String> Function(
  Pairer made,
  String hub, {
  required bool silent,
  required HubSigning signing,
});

final homePairing = Store<HomePairing>.accum(
  (_) =>
      (made, hub, {required silent, required signing}) =>
          made.initiate(hub, silent: silent, hub: signing),
  debugLabel: "homePairing",
);

final kept = Store<({String edge, String hub})?>.accum((ctx) {
  ctx.on(plan, (next) async* {
    if (next == null) {
      return;
    }
    final keys = (edge: next.edge.presharedKey, hub: next.hub.presharedKey);
    if (keys != ctx.current) {
      await keeper(ctx).rekeyed(edge: keys.edge, hub: keys.hub);
      yield keys;
    }
  }, concurrency: Concurrency.queue);
  return null;
}, debugLabel: "kept");

final rotation = Store<Rotation>.accum((ctx) {
  // Key freshness policy (docs/reactive.md, the clocks that stay): the edge
  // key is rotated every two minutes so a recorded session is undone up to
  // the last fresh key. It never stands in for noticing anything.
  final timer = Timer.periodic(Rotation.every, (_) => rotationDue(ctx));
  ctx
    ..on(ctx.dispose, (_) async* {
      timer.cancel();
    })
    ..on(held, (kept) async* {
      if (kept is HeldMember) {
        if (await keeper(ctx).pendingEdge() case final String left) {
          yield Rotation(fallback: left, switched: DateTime.now());
        }
      }
    })
    ..on(edgeRejoined, (_) async* {
      await keeper(ctx).keepPendingEdge(null);
      yield const Rotation();
    })
    ..on(rotationDue, (_) async* {
      final current = ctx.read(plan);
      final at = ctx.read(deployment);
      if (!ctx.read(active) || current == null || at == null) {
        return;
      }
      if (held(ctx) case HeldMember(:final edgeBase)) {
        try {
          final rotated = await Rotator(tunnel(ctx))
              .rotate(at, edgeBase, keeper(ctx).keepPendingEdge);
          switch (rotated) {
            case RotatedConfirmed(:final key):
              edgeRekeyed(ctx, key);
              await keeper(ctx).keepPendingEdge(null);
              yield const Rotation();
            case RotatedUnanswered(:final key):
              note(
                ctx,
                "follow",
                "the edge did not confirm the new key: using it, the old one "
                    "kept as a fallback",
              );
              edgeRekeyed(ctx, key);
              yield Rotation(
                fallback: current.edge.presharedKey,
                switched: DateTime.now(),
              );
            case RotatedRefused():
              note(ctx, "follow", "the edge refused to confirm a new key");
              await keeper(ctx).keepPendingEdge(null);
          }
        } on Object catch (error) {
          note(ctx, "follow", "rotating the edge's key: ${described(error)}");
          return;
        }
      }
    }, concurrency: Concurrency.drop)
    ..on(handshakesRead, (handshakes) async* {
      final current = ctx.read(plan);
      if (current == null || !ctx.read(active)) {
        return;
      }
      if (ctx.current.heard(handshakes[current.edge.publicKey] ?? 0)) {
        await keeper(ctx).keepPendingEdge(null);
        yield const Rotation();
      }
    });
  return const Rotation();
}, debugLabel: "rotation");

final pairing = Store<String?>.accum((ctx) {
  final answered = <String>{};
  final waiting = <String, ({String previous, DateTime at, String key})>{};
  final confirmed = <String, String>{};
  unawaited(keeper(ctx).confirmed().then(confirmed.addAll));
  var handshakeTimes = const <String, int>{};
  // Re-pairing policy (docs/reactive.md, the clocks that stay): every link
  // gets a fresh key every two minutes. Pairing because something changed
  // happens on the event itself: the wake chain, a silent home link.
  final timer = Timer.periodic(Rotation.every, (_) => pairingDue(ctx));
  Pairer? pairer() {
    final at = ctx.read(deployment);
    final own = ctx.read(ownKey);
    final kept = held(ctx);
    return at == null || own == null || kept is! HeldMember
        ? null
        : Pairer(tunnel(ctx), at, own, kept.privateKey, kept.edgeBase);
  }

  bool silent(String peer, DateTime now) =>
      now.difference(
        DateTime.fromMillisecondsSinceEpoch(handshakeTimes[peer] ?? 0),
      ) >
      const Duration(minutes: 3);

  final failures = <String, int>{};
  final retries = <String, Timer>{};
  // Peers whose backstop has fired: until an event names them again, a
  // failure arms no other backstop.
  final spent = <String>{};
  final refused = <String>{};
  var homeFailures = 0;
  Timer? homeRetry;
  Future<String?>? homeUnderWay;

  void homeSettled() {
    homeFailures = 0;
    homeRetry?.cancel();
    homeRetry = null;
  }

  void adopted(String peer, String previous, String key) {
    waiting[peer] = (
      previous: waiting[peer]?.previous ?? confirmed[peer] ?? previous,
      at: DateTime.now(),
      key: key,
    );
    final current = ctx.read(plan);
    if (peer == current?.hub.publicKey) {
      hubRekeyed(ctx, key);
    } else {
      fellowRekeyed(ctx, (publicKey: peer, key: key));
    }
  }

  Future<void> pairWith(Pairer made, Fellow fellow) async {
    final peer = fellow.publicKey;
    try {
      adopted(
        peer,
        fellow.presharedKey,
        await made.initiate(
          peer,
          machine: fellow.machine ? fellow.address : null,
        ),
      );
      failures.remove(peer);
      retries.remove(peer)?.cancel();
      spent.remove(peer);
    } on Object catch (error) {
      if (error is GrpcError && error.code == StatusCode.permissionDenied) {
        failures.remove(peer);
        retries.remove(peer)?.cancel();
        spent.remove(peer);
        fellowUnconfirmed(ctx, peer);
        if (refused.add(peer)) {
          note(
            ctx,
            "follow",
            "the edge refuses pairing with ${fellow.name}: "
                "${described(error)}; not offering again until it lists it",
          );
        }
        return;
      }
      final failed = failures[peer] = (failures[peer] ?? 0) + 1;
      retries.remove(peer)?.cancel();
      // The retry chain's one backstop: a failed pairing is tried again on
      // the next network event or when the peer is named or heard again, and
      // only if none of those comes, once after a minute. When that try fails
      // too, only the next event tries again.
      if (!spent.contains(peer)) {
        retries[peer] = Timer(Rotation.backstop, () {
          note(
            ctx,
            "follow",
            "pairing with ${fellow.name}: no event in "
                "${Rotation.backstop.inSeconds} s, trying again (backstop)",
          );
          spent.add(peer);
          fellowPairingDue(ctx, peer);
        });
      }
      fellowUnconfirmed(ctx, peer);
      if (fellow.machine) {
        note(
          ctx,
          "follow",
          "pairing with ${fellow.name} failed (attempt $failed): "
              "${described(error)}; again on the next event",
        );
      }
    }
  }

  Future<String?> attemptHome(Pairer made, Side hub, Deployment at) async {
    try {
      adopted(
        hub.publicKey,
        hub.presharedKey,
        await ctx
            .read(homePairing)(
              made,
              hub.publicKey,
              silent: silent(hub.publicKey, DateTime.now()),
              signing: at.hubSigning,
            )
            .timeout(Rotation.homeWithin),
      );
      homeSettled();
      note(ctx, "follow", "paired with home: a new key for the home link");
      return null;
    } on Object catch (error) {
      final failed = ++homeFailures;
      final wait = Rotation.homeRetryAfter(failed);
      homeRetry?.cancel();
      homeRetry = ctx.read(active)
          ? Timer(wait, () => homePairingDue(ctx))
          : null;
      note(
        ctx,
        "follow",
        "pairing with home failed (attempt $failed): ${described(error)}; "
            "again in ${wait.inSeconds} s",
      );
      final reason = error is GrpcError
          ? error.message ?? error.codeName
          : "$error";
      return "Pairing with home failed: $reason";
    }
  }

  Future<String?> pairHome(Pairer made, Side hub, Deployment at) =>
      homeUnderWay ??= attemptHome(
        made,
        hub,
        at,
      ).whenComplete(() => homeUnderWay = null);

  void retryFailed(bool Function(String peer) named) {
    for (final peer in {...retries.keys, ...spent}.where(named).toList()) {
      retries.remove(peer)?.cancel();
      spent.remove(peer);
      fellowPairingDue(ctx, peer);
    }
  }

  ctx
    ..on(ctx.dispose, (_) async* {
      timer.cancel();
      homeRetry?.cancel();
      for (final retry in retries.values) {
        retry.cancel();
      }
    })
    ..on(networkChanged, (_) async* {
      retryFailed((_) => true);
      if (homeFailures > 0) {
        homePairingDue(ctx);
      }
    })
    ..on(active, (_) async* {
      // Switching off cancels a pending backstop; switching on starts afresh.
      for (final retry in retries.values) {
        retry.cancel();
      }
      retries.clear();
      spent.clear();
      homeSettled();
    })
    ..on(approved, (yes) async* {
      if (yes) {
        pairingDue(ctx);
      }
    })
    ..on(links, (alive) async* {
      retryFailed(alive.contains);
      final current = ctx.read(plan);
      if (ctx.current != null &&
          current != null &&
          (alive.contains(current.hub.publicKey) ||
              alive.contains(current.edge.publicKey))) {
        pairingDue(ctx);
      }
    })
    ..on(handshakesRead, (read) async* {
      handshakeTimes = read;
      final current = ctx.read(plan);
      final now = DateTime.now();
      final keys = {
        if (current != null) current.hub.publicKey: current.hub.presharedKey,
        for (final fellow in current?.neighbours ?? const <Fellow>[])
          fellow.publicKey: fellow.presharedKey,
      };
      for (final MapEntry(key: peer, value: key) in keys.entries) {
        final last = DateTime.fromMillisecondsSinceEpoch(read[peer] ?? 0);
        final expecting = waiting[peer];
        final after = expecting != null
            ? last.isAfter(expecting.at) && key == expecting.key
            : !confirmed.containsKey(peer) &&
                  (read[peer] ?? 0) > 0 &&
                  now.difference(last) < const Duration(minutes: 2);
        if (after) {
          if (confirmed[peer] != key) {
            confirmed[peer] = key;
            unawaited(keeper(ctx).keepConfirmed(Map.of(confirmed)));
          }
          waiting.remove(peer);
        }
      }
      for (final MapEntry(key: peer, value: pending)
          in waiting.entries.toList()) {
        if (now.difference(pending.at) > const Duration(minutes: 3)) {
          waiting.remove(peer);
          note(
            ctx,
            "follow",
            "no handshake on the new key with ${PlanChanges.short(peer)} "
                "for three minutes: back to the previous key",
          );
          if (peer == current?.hub.publicKey) {
            hubRekeyed(ctx, pending.previous);
          } else {
            fellowRekeyed(ctx, (publicKey: peer, key: pending.previous));
          }
        }
      }
      final home = current == null ? 0 : read[current.hub.publicKey] ?? 0;
      if (ctx.current != null &&
          home > 0 &&
          now.difference(DateTime.fromMillisecondsSinceEpoch(home)) <
              Plan.freshFor) {
        yield null;
      }
    })
    ..on(pairingDue, (_) async* {
      final current = ctx.read(plan);
      final made = pairer();
      final at = ctx.read(deployment);
      if (!ctx.read(active) ||
          !ctx.read(approved) ||
          current == null ||
          made == null ||
          at == null) {
        return;
      }
      yield await pairHome(made, current.hub, at);
      for (final fellow in current.neighbours) {
        if ((fellow.machine || made.own.compareTo(fellow.publicKey) < 0) &&
            !refused.contains(fellow.publicKey) &&
            !retries.containsKey(fellow.publicKey)) {
          await pairWith(made, fellow);
        }
      }
    }, concurrency: Concurrency.drop)
    ..on(homePairingDue, (_) async* {
      final current = ctx.read(plan);
      final made = pairer();
      final at = ctx.read(deployment);
      if (!ctx.read(active) ||
          !ctx.read(approved) ||
          current == null ||
          made == null ||
          at == null) {
        return;
      }
      yield await pairHome(made, current.hub, at);
    }, concurrency: Concurrency.drop)
    ..on(fellowStartedAgain, (peer) async* {
      final own = ctx.read(ownKey);
      final fellow = ctx
          .read(plan)
          ?.neighbours
          .firstWhereOrNull((fellow) => fellow.publicKey == peer);
      if (own != null &&
          fellow != null &&
          !refused.contains(peer) &&
          (fellow.machine || own.compareTo(peer) < 0)) {
        retries.remove(peer)?.cancel();
        spent.remove(peer);
        fellowPairingDue(ctx, peer);
      }
    })
    ..on(fellowPairingDue, (peer) async* {
      retries.remove(peer);
      final made = pairer();
      final fellow = ctx
          .read(plan)
          ?.neighbours
          .firstWhereOrNull((fellow) => fellow.publicKey == peer);
      if (!ctx.read(active) ||
          !ctx.read(approved) ||
          made == null ||
          fellow == null ||
          refused.contains(peer)) {
        failures.remove(peer);
        return;
      }
      await pairWith(made, fellow);
    }, concurrency: Concurrency.queue)
    ..on(neighboursMet, (listed) async* {
      final named = listed.map((neighbour) => neighbour.publicKey).toSet();
      refused.removeAll(named);
      retryFailed(named.contains);
    })
    ..on(pairsOffered, (offers) async* {
      final known = ctx
          .read(plan)
          ?.neighbours
          .map((fellow) => fellow.publicKey);
      final made = pairer();
      if (made == null || known == null) {
        return;
      }
      final fellows = {
        for (final fellow in ctx.read(plan)?.neighbours ?? const <Fellow>[])
          fellow.publicKey: fellow.presharedKey,
      };
      final now = DateTime.now();
      for (final offer in offers.take(16)) {
        final current = fellows[offer.fromKey] ?? "";
        final String identity;
        try {
          identity = await made.proofKey(offer.fromKey);
        } on Object catch (_) {
          continue;
        }
        final issued = offer.issuedUnix.toInt();
        final timely =
            (now.millisecondsSinceEpoch ~/ 1000 - issued).abs() <= 30;
        final proven = const ListEquality<int>().equals(
          identity.pairMac(
            PairProof.offerBytes(
              offer.fromKey,
              made.own,
              offer.kemPublicKey,
              issued,
            ),
          ),
          offer.proof,
        );
        if (answered.length > 1024) {
          answered.clear();
        }
        if (answered.add(sha256.convert(offer.kemPublicKey).toString()) &&
            timely &&
            known.contains(offer.fromKey) &&
            proven) {
          try {
            await made.respond(
              offer,
              identity,
              (key) => adopted(offer.fromKey, current, key),
            );
          } on Object catch (_) {}
        }
      }
    }, concurrency: Concurrency.queue);
  return null;
}, debugLabel: "pairing");
