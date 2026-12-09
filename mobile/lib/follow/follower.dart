import "dart:async";
import "dart:convert";
import "dart:math";

import "package:caffeine/caffeine.dart";
import "package:collection/collection.dart";
import "package:crypto/crypto.dart";
import "package:fast_immutable_collections/fast_immutable_collections.dart";
import "package:fixnum/fixnum.dart";
import "package:flutter/services.dart";
import "package:grpc/grpc.dart";
import "package:island/follow/directory.dart";
import "package:island/follow/local.dart";
import "package:island/gen/island/v1/island.pb.dart";
import "package:island/island/edge.dart";
import "package:island/island/keeper.dart";
import "package:island/island/model/applied.dart";
import "package:island/island/model/deployment.dart";
import "package:island/island/model/held.dart";
import "package:island/island/model/kept_hub.dart";
import "package:island/island/model/network.dart";
import "package:island/island/model/plan.dart";
import "package:island/island/model/status.dart";
import "package:island/island/store/sampler.dart";
import "package:island/lock/model/roster_check.dart";
import "package:island/logs/store/shipping.dart";
import "package:island_tunnel/island_tunnel.dart";

const followStarted = Event<void>(debugLabel: "followStarted");
const edgeRekeyed = Event<String>(debugLabel: "edgeRekeyed");
const hubRekeyed = Event<String>(debugLabel: "hubRekeyed");
const fellowRekeyed = Event<({String publicKey, String key})>(
  debugLabel: "fellowRekeyed",
);
const neighboursMet = Event<IList<Neighbour>>(debugLabel: "neighboursMet");
const rosterHeard = Event<SignedRoster>(debugLabel: "rosterHeard");
const directoryHeard = Event<SignedDirectory>(debugLabel: "directoryHeard");
const edgeRosterHeard = Event<SignedRoster>(debugLabel: "edgeRosterHeard");
const vouchedDigest = Event<List<int>>(debugLabel: "vouchedDigest");

final homeDigest = Store<List<int>?>.accum((ctx) {
  ctx
    ..on(vouchedDigest, (digest) async* {
      yield digest;
    })
    ..on(edgeRosterHeard, (signed) async* {
      final vouched = ctx.current;
      if (vouched != null &&
          const ListEquality<int>().equals(
            SignedRosterCheck.digest(signed.roster),
            vouched,
          )) {
        rosterHeard(ctx, signed);
      } else {
        hubRosterAsked(ctx);
      }
    }, concurrency: Concurrency.queue);
  return null;
}, debugLabel: "homeDigest");
const pairsAsked = Event<void>(debugLabel: "pairsAsked");
const handshakesRead = Event<Map<String, int>>(debugLabel: "handshakesRead");
const fellowUnconfirmed = Event<String>(debugLabel: "fellowUnconfirmed");
const fellowStartedAgain = Event<String>(debugLabel: "fellowStartedAgain");
const handshakesMissed = Event<void>(debugLabel: "handshakesMissed");
const tunnelRead = Event<({String? digest})>(debugLabel: "tunnelRead");
const heldChanged = Event<Held>(debugLabel: "heldChanged");
const activeSet = Event<bool>(debugLabel: "activeSet");

final tunnel = Store<IslandTunnel>.accum(
  (_) => const IslandTunnel(),
  debugLabel: "tunnel",
);

final keeper = Store<Keeper>.accum((_) => const Keeper(), debugLabel: "keeper");

void note(
  StoreAcc<Object?> ctx,
  String category,
  String message, {
  bool error = false,
}) {
  unawaited(tunnel(ctx).log(category, message, error: error));
  logWritten(ctx);
}

String startedAfresh() {
  final random = Random.secure();
  return base64Encode([
    for (var byte = 0; byte < 16; byte++) random.nextInt(256),
  ]);
}

String described(Object error) => switch (error) {
  GrpcError(:final message, :final codeName) => message ?? codeName,
  PlatformException(:final message, :final code) => message ?? code,
  Exception() => "$error",
  _ => "${error.runtimeType}",
};

final active = Store<bool>.accum((ctx) {
  ctx.on(activeSet, (on) async* {
    yield on;
  });
  return false;
}, debugLabel: "active");

final held = Store<Held>.accum((ctx) {
  ctx
    ..on(followStarted, (_) async* {
      yield await keeper(ctx).read();
    }, concurrency: Concurrency.restart)
    ..on(heldChanged, (next) async* {
      yield next;
    });
  return const Held.unread();
}, debugLabel: "held");

const deploymentAsked = Event<void>(debugLabel: "deploymentAsked");

final deployment = Store<Deployment?>.accum((ctx) {
  ctx.on(deploymentAsked, (_) async* {
    yield await const Edge().deployment();
  }, concurrency: Concurrency.drop);
  deploymentAsked(ctx);
  return null;
}, debugLabel: "deployment");

const trustedAsked = Event<void>(debugLabel: "trustedAsked");

final trusted = Store<({SignedRoster signed, Roster roster})?>.accum((ctx) {
  ctx
    ..on(trustedAsked, (_) async* {
      if (await keeper(ctx).roster() case final SignedRoster signed) {
        final roster = Roster.fromBuffer(signed.roster);
        yield (signed: signed, roster: roster);
        await followNetwork(ctx, roster);
      }
    }, concurrency: Concurrency.drop)
    ..on(rosterHeard, (signed) async* {
      final at = ctx.read(deployment);
      final current = ctx.current;
      if (at == null ||
          (current != null &&
              base64Encode(current.signed.roster) ==
                  base64Encode(signed.roster))) {
        return;
      }
      final accepted = await signed.verified(
        current: current?.signed,
        deployment: at,
        tunnel: tunnel(ctx),
      );
      if (accepted != null) {
        final moved = !const ListEquality<int>().equals(
          accepted.network,
          current?.roster.network ?? const <int>[],
        );
        await keeper(ctx)
            .keepRoster(moved ? signed : (signed.deepCopy()..clearNetwork()));
        yield (signed: signed, roster: accepted);
        await followNetwork(ctx, accepted, moved ? signed.network : null);
      }
    }, concurrency: Concurrency.queue);
  trustedAsked(ctx);
  return null;
}, debugLabel: "trusted");

Future<void> followNetwork(
  StoreAcc<Object?> ctx,
  Roster roster, [
  List<int>? carried,
]) async {
  final named = roster.network;
  final at = ctx.read(deployment) ?? await const Edge().deployment();
  if (named.isEmpty ||
      at == null ||
      const ListEquality<int>().equals(at.encoded.networkDigest, named)) {
    return;
  }
  bool naming(List<int> bytes) =>
      const ListEquality<int>().equals(bytes.networkDigest, named);
  var found = carried != null && naming(carried) ? carried : null;
  for (final kept in await keeper(ctx).history()) {
    if (found == null && kept.network.isNotEmpty && naming(kept.network)) {
      found = kept.network;
    }
  }
  if (found == null) {
    try {
      var after = Int64.ZERO;
      while (found == null) {
        final batch = await Edge.history(at, after);
        if (batch.isEmpty) {
          break;
        }
        for (final signed in batch) {
          if (found == null && naming(signed.network)) {
            found = signed.network;
          }
        }
        after = Roster.fromBuffer(batch.last.roster).version;
      }
    } on Object catch (_) {}
  }
  if (found == null || DeploymentNetwork.decoded(found) == null) {
    note(
      ctx,
      "follow",
      "the roster names a network descriptor this device does not hold yet",
    );
    return;
  }
  await keeper(ctx).keepNetwork(found);
  note(ctx, "follow", "took the network descriptor the roster names");
  deploymentAsked(ctx);
}

final pairKeys = Store<IMap<String, String>>.accum((ctx) {
  ctx
    ..on(pairsAsked, (_) async* {
      yield (await keeper(ctx).pairs()).lock;
    }, concurrency: Concurrency.drop)
    ..on(fellowRekeyed, (paired) async* {
      final next = ctx.current.add(paired.publicKey, paired.key);
      await keeper(ctx).keepPairs(next.unlock);
      yield next;
    }, concurrency: Concurrency.queue);
  pairsAsked(ctx);
  return const IMapConst({});
}, debugLabel: "pairKeys");

const hubRosterAsked = Event<void>(debugLabel: "hubRosterAsked");

final hubRoster = Store<void>.accum((ctx) {
  ctx.on(hubRosterAsked, (_) async* {
    final at = ctx.read(deployment);
    if (at == null || !ctx.read(active)) {
      return;
    }
    try {
      await syncWithHome(ctx, at);
    } on Object catch (_) {}
  }, concurrency: Concurrency.drop);
}, debugLabel: "hubRoster");

Future<void> syncWithHome(StoreAcc<Object?> ctx, Deployment at) async {
  if (ctx.read(approved)) {
    try {
      await _syncWithHub(ctx, at);
      return;
    } on Object catch (_) {}
  }
  final kept = ctx.read(held);
  if (kept is! HeldMember) {
    return;
  }
  var after = ctx.read(trusted)?.roster.version ?? Int64.ZERO;
  while (true) {
    final batch = await Edge.edgeHistory(at, kept.edgeBase, after);
    if (batch.isEmpty) {
      break;
    }
    for (final signed in batch) {
      rosterHeard(ctx, signed);
    }
    after = Roster.fromBuffer(batch.last.roster).version;
  }
}

Future<void> _syncWithHub(StoreAcc<Object?> ctx, Deployment at) async {
  final homeHolds = await Edge.current(at);
  final mine = ctx.read(trusted)?.roster.version ?? Int64.ZERO;
  final theirs = homeHolds == null
      ? Int64.ZERO
      : Roster.fromBuffer(homeHolds.roster).version;
  if (theirs.unsigned > mine.unsigned) {
    var after = mine;
    while (true) {
      final batch = await Edge.history(at, after);
      if (batch.isEmpty) {
        break;
      }
      for (final signed in batch) {
        rosterHeard(ctx, signed);
      }
      after = Roster.fromBuffer(batch.last.roster).version;
      if (after.unsigned >= theirs.unsigned) {
        break;
      }
    }
  } else if (theirs.unsigned < mine.unsigned) {
    for (final signed in await keeper(ctx).history()) {
      if (Roster.fromBuffer(signed.roster).version.unsigned > theirs.unsigned) {
        await Edge.deliver(at, signed);
      }
    }
  }
}

const hubEndpointAsked = Event<void>(debugLabel: "hubEndpointAsked");

final savedHub = Store<String?>.accum((ctx) {
  ctx.on(hubEndpointAsked, (_) async* {
    yield await keeper(ctx).hubEndpoint();
  }, concurrency: Concurrency.drop);
  hubEndpointAsked(ctx);
  return null;
}, debugLabel: "savedHub");

const hubCandidatesAsked = Event<void>(debugLabel: "hubCandidatesAsked");

final savedHubCandidates = Store<KeptHub?>.accum((ctx) {
  ctx
    ..on(hubCandidatesAsked, (_) async* {
      yield ctx.read(held) is HeldMember
          ? await keeper(ctx).hubCandidates()
          : null;
    }, concurrency: Concurrency.restart)
    ..on(held, (_) async* {
      hubCandidatesAsked(ctx);
    });
  hubCandidatesAsked(ctx);
  return null;
}, debugLabel: "savedHubCandidates");

const ownKeyAsked = Event<String>(debugLabel: "ownKeyAsked");

final ownKey = Store<String?>.accum((ctx) {
  ctx
    ..on(ownKeyAsked, (private) async* {
      yield await tunnel(ctx).publicKey(private);
    }, concurrency: Concurrency.restart)
    ..on(held, (kept) async* {
      if (kept case HeldMember(:final privateKey)) {
        ownKeyAsked(ctx, privateKey);
      }
    });
  if (held(ctx) case HeldMember(:final privateKey)) {
    ownKeyAsked(ctx, privateKey);
  }
  return null;
}, debugLabel: "ownKey");

final approved = Store<bool>.derive((ctx) {
  final at = deployment(ctx);
  final own = ownKey(ctx);
  final roster = trusted(ctx)?.roster;
  return at != null &&
      own != null &&
      (!at.lockdown || roster?.admitting(own) != null);
}, debugLabel: "approved");

final plan = Store<Plan?>.accum((ctx) {
  Plan? fresh() =>
      (switch ((held(ctx), ctx.read(deployment))) {
            (
              HeldMember(:final privateKey, :final membership),
              final Deployment at,
            ) =>
              switch ((membership.plan(privateKey, at), ctx.read(savedHub))) {
                (final Plan planned, final String endpoint) => planned.movedHub(
                  endpoint,
                ),
                (final planned, _) => planned,
              },
            _ => null,
          })
          ?.copyWith(start: startedAfresh())
          .cameUp(DateTime.now())
          .remembered(ctx.read(savedHubCandidates));
  IList<String>? reported;
  ctx
    ..on(held, (_) async* {
      yield fresh();
    })
    ..on(deployment, (at) async* {
      yield switch ((ctx.current, at)) {
        (final Plan current, final Deployment pinned) => current.repinned(
          pinned,
        ),
        _ => fresh(),
      };
    })
    ..on(savedHub, (endpoint) async* {
      if (ctx.current case final Plan current
          when endpoint != null && current.hub.endpoint == null) {
        yield current.movedHub(endpoint);
      }
    })
    ..on(savedHubCandidates, (kept) async* {
      if (ctx.current case final Plan current when kept != null) {
        yield current.remembered(kept).hubChosen(DateTime.now());
      }
    })
    ..on(tunnelStarted, (_) async* {
      yield ctx.current?.cameUp(DateTime.now());
    })
    ..on(edgeRekeyed, (key) async* {
      yield ctx.current?.rekeyedEdge(key);
    })
    ..on(hubRekeyed, (key) async* {
      yield ctx.current?.rekeyedHub(key);
    })
    ..on(fellowRekeyed, (paired) async* {
      yield ctx.current?.rekeyedFellow(paired.publicKey, paired.key);
    })
    ..on(neighboursMet, (listed) async* {
      final at = ctx.read(deployment);
      if (ctx.current case final Plan current when at != null) {
        final roster = ctx.read(trusted)?.roster;
        yield current.met(
          listed
              .map((neighbour) => neighbour.fellow(roster, at))
              .nonNulls
              .toIList(),
          ctx.read(pairKeys).unlock,
        );
      }
    })
    ..on(directoryHeard, (signed) async* {
      final at = ctx.read(deployment);
      if (at == null) {
        return;
      }
      final endpoints = await signed.located(
        at: at,
        tunnel: tunnel(ctx),
        now: DateTime.now(),
      );
      if (endpoints != null) {
        vouchedDigest(ctx, endpoints.rosterDigest);
        if (SignedDirectoryCheck.newerRoster(
          endpoints.rosterVersion,
          ctx.read(trusted)?.roster.version,
        )) {
          hubRosterAsked(ctx);
        }
        if (Directory.fromBuffer(signed.directory) case final listed
            when listed.hasLogDrain()) {
          logDrainHeard(ctx, listed.logDrain);
        }
        if (endpoints.hub case final String hub
            when hub != ctx.read(savedHub)) {
          await keeper(ctx).keepHubEndpoint(hub);
          hubEndpointAsked(ctx);
        }
        yield ctx.current?.located(endpoints, own: ctx.read(ownKey));
      }
    }, concurrency: Concurrency.queue)
    ..on(homeDirectoryHeard, (signed) async* {
      final at = ctx.read(deployment);
      if (at == null) {
        return;
      }
      final endpoints = await signed.located(
        at: at,
        tunnel: tunnel(ctx),
        now: DateTime.now(),
        fromHome: true,
      );
      if ((endpoints, ctx.current) case (
        final Located seen,
        final Plan current,
      )) {
        if (Directory.fromBuffer(signed.directory) case final listed
            when listed.hasLogDrain()) {
          logDrainHeard(ctx, listed.logDrain);
        }
        if (seen.rosterVersion != ctx.read(trusted)?.roster.version) {
          hubRosterAsked(ctx);
        }
        final next = current.located(
          seen,
          machines: at.machines,
          kept: ctx.read(pairKeys).unlock,
          own: ctx.read(ownKey),
        );
        if (next.hubKept case final KeptHub kept when kept != current.hubKept) {
          await keeper(ctx).keepHubCandidates(kept);
        }
        final again = current.startedAgain(seen);
        final first = current.firstStarted(seen);
        for (final fellow in current.neighbours.where(
          (fellow) =>
              current.direct.contains(fellow.publicKey) &&
              !next.direct.contains(fellow.publicKey),
        )) {
          note(
            ctx,
            "follow",
            again.contains(fellow.publicKey)
                ? "${fellow.name} started again: through home until it answers"
                : "${fellow.name} goes through home until it answers on the "
                      "new path",
          );
        }
        yield next;
        for (final key in again.union(first)) {
          fellowStartedAgain(ctx, key);
        }
      }
    }, concurrency: Concurrency.queue)
    ..on(fellowUnconfirmed, (key) async* {
      if (ctx.current case final Plan current
          when current.direct.contains(key)) {
        final name = current.neighbours
            .where((fellow) => fellow.publicKey == key)
            .map((fellow) => fellow.name)
            .join();
        note(
          ctx,
          "follow",
          "pairing with $name failed while direct: through home until it "
              "answers again",
        );
        yield current.unconfirmed(key, DateTime.now());
      }
    })
    ..on(localsRead, (own) async* {
      yield ctx.current?.sited(reported ?? own);
    })
    ..on(networkChanged, (own) async* {
      final before = reported;
      reported = own;
      if ((before, ctx.current) case (
        final IList<String> was,
        final Plan current,
      )) {
        final moved = current.moved(was, own, DateTime.now());
        note(ctx, "follow", moved.said);
        yield moved.plan;
      }
    })
    ..on(handshakesRead, (handshakes) async* {
      final current = ctx.current;
      final next = current?.routed(handshakes, DateTime.now());
      noteHubBack(ctx, current, next);
      yield next;
    })
    ..on(ladderDue, (due) async* {
      yield routedWhenDue(ctx.current, due, ctx.read(wallClock)());
    })
    ..on(handshakesMissed, (_) async* {
      final current = ctx.current;
      final next = current?.unheard(DateTime.now());
      noteHubBack(ctx, current, next);
      yield next;
    });
  return fresh();
}, debugLabel: "plan");

void noteHubBack(StoreAcc<Object?> ctx, Plan? before, Plan? after) {
  if ((before?.hubLocal, after) case (final String local, final Plan next)
      when next.hubLocal == null && next.hubSilent.containsKey(local)) {
    note(
      ctx,
      "follow",
      "home did not answer on $local: back to its public endpoint "
          "${next.hub.endpoint ?? "unknown"}",
    );
  }
}

const applyAsked = Event<void>(debugLabel: "applyAsked");
const restartSet = Event<Restart>(debugLabel: "restartSet");

final restart = Store<Restart>.accum((ctx) {
  ctx.on(restartSet, (next) async* {
    yield next;
  });
  return noRestart;
}, debugLabel: "restart");

final wallClock = Store<DateTime Function()>.accum(
  (_) => DateTime.now,
  debugLabel: "wallClock",
);

const ladderDue = Event<DateTime>(debugLabel: "ladderDue");

// A timer can fire a little before the wall clock reaches the deadline it
// was set for; the ladder is moved as of that deadline, so an early fire
// still moves it and the next deadline is scheduled.
Plan? routedWhenDue(Plan? current, DateTime due, DateTime now) =>
    current?.routed(current.heard.unlock, now.isBefore(due) ? due : now);

final ladderClock = Store<void>.accum((ctx) {
  Timer? next;
  void scheduled(Plan? current) {
    next?.cancel();
    final now = ctx.read(wallClock)();
    final due = current?.ladderDue(now);
    if (due == null || !ctx.read(active)) {
      return;
    }
    final wait = due.difference(now);
    // The endpoint ladder's own clock: a rung that has not answered within
    // its bound (Trial.tryFor) is left for the next, and an exhausted ladder
    // is walked once more after Trial.restFor, its one backstop. It fires
    // only at those deadlines, so a neighbour that never answers, which no
    // pushed reading reports, still gets its ladder walked.
    next = Timer(
      wait < const Duration(seconds: 1) ? const Duration(seconds: 1) : wait,
      () => ladderDue(ctx, due),
    );
  }

  ctx
    ..on(ctx.dispose, (_) async* {
      next?.cancel();
    })
    ..on(plan, (current) async* {
      scheduled(current);
    })
    ..on(active, (_) async* {
      scheduled(ctx.read(plan));
    });
  scheduled(ctx.read(plan));
}, debugLabel: "ladderClock");

final links = Store<ISet<String>>.accum((ctx) {
  ctx.on(handshakesRead, (read) async* {
    yield Plan.alive(read, DateTime.now());
  });
  return const ISetConst({});
}, debugLabel: "links");

const tunnelStarted = Event<void>(debugLabel: "tunnelStarted");
const restartDue = Event<String>(debugLabel: "restartDue");

final applied = Store<Applied>.accum((ctx) {
  ctx
    ..read(active)
    ..read(restart)
    ..read(links);
  Timer? backstop;
  Timer? silence;
  var attempts = 0;
  var starting = false;
  var started = false;
  var retryAt = DateTime.fromMillisecondsSinceEpoch(0);
  // The backstop has fired: until an event (network, wake, the tunnel's
  // state, a running tunnel, switching on or off) a failure arms no other.
  var spent = false;
  void restarting() => restartSet(ctx, (
    attempt: attempts,
    starting: starting,
    retryAt: attempts == 0 || backstop == null
        ? 0
        : retryAt.millisecondsSinceEpoch,
  ));
  void retryLater(String why) {
    if (backstop != null || spent) {
      return;
    }
    retryAt = DateTime.now().add(Applied.retryBackstop);
    // The restart chain's one backstop: a failed start is tried again on the
    // next network, wake or tunnel-state event, and only if none comes, once
    // after a minute.
    backstop = Timer(Applied.retryBackstop, () {
      backstop = null;
      spent = true;
      restartDue(ctx, why);
    });
  }

  void settled() {
    backstop?.cancel();
    backstop = null;
  }

  void watched(ISet<String> alive) {
    final current = ctx.read(plan);
    if (!ctx.read(active) || current == null || ctx.current.config == null) {
      silence?.cancel();
      silence = null;
      return;
    }
    if (alive.contains(current.hub.publicKey) &&
        alive.contains(current.edge.publicKey)) {
      silence?.cancel();
      silence = null;
      return;
    }
    // The watchdog is the link chains' one backstop: rejoining and pairing
    // run the moment a link goes silent, and only if neither brought it back
    // for ten minutes is the tunnel restarted.
    silence ??= Timer(Applied.silentBackstop, () {
      silence = null;
      final now = ctx.read(links);
      final home = now.contains(current.hub.publicKey);
      final edge = now.contains(current.edge.publicKey);
      if (home && edge) {
        return;
      }
      restartDue(
        ctx,
        "${home
            ? "the edge"
            : edge
            ? "home"
            : "neither home nor the edge"} "
        "has not answered for ${Applied.silentBackstop.inMinutes} min",
      );
    });
  }

  Plan? last;
  Stream<Applied> apply(Plan? next) async* {
    final config = next?.config;
    if (!ctx.read(active) ||
        next == null ||
        config == null ||
        config == ctx.current.config) {
      return;
    }
    final changes = next.changesFrom(last);
    try {
      final done = await tunnel(ctx)
          .apply(config, edge: next.edge.allowedIps.first.split("/").first);
      if (!done || !ctx.read(active)) {
        note(
          ctx,
          "follow",
          "not applied: island is off (the saved choice says off)",
        );
        yield const Applied();
        return;
      }
      last = next;
      settled();
      spent = false;
      note(ctx, "follow", "applied: $changes");
      yield Applied(config: config);
      watched(ctx.read(links));
      if (!started) {
        started = true;
        tunnelStarted(ctx);
      }
    } on Object catch (error) {
      note(
        ctx,
        "follow",
        "applying failed, again on the next event: ${described(error)}",
        error: true,
      );
      yield Applied(config: ctx.current.config, failure: described(error));
      retryLater("applying failed");
    }
  }

  Stream<Applied> restartNow(String reason) async* {
    note(ctx, "watchdog", "restarting the tunnel: $reason");
    await tunnel(ctx).down();
    if (!ctx.read(active)) {
      note(ctx, "watchdog", "island was turned off meanwhile: not starting");
      yield const Applied();
      return;
    }
    yield const Applied();
    applyAsked(ctx);
  }

  Stream<Applied> attempt() async* {
    if (starting) {
      final why =
          await tunnel(ctx).lastError() ??
          ctx.current.failure ??
          "the system did not bring the tunnel up";
      note(
        ctx,
        "follow",
        "attempt $attempts did not bring the tunnel up: $why; again on the "
            "next event",
        error: true,
      );
      yield Applied(failure: why);
    } else if (attempts == 0) {
      final shows = (await tunnel(ctx).state())?.name ?? "unknown";
      note(
        ctx,
        "follow",
        "the tunnel stopped while island is on (the system shows it $shows)",
      );
    }
    attempts++;
    starting = true;
    note(ctx, "follow", "starting the tunnel again: attempt $attempts");
    settled();
    retryLater("the tunnel is still down");
    restarting();
    yield Applied(failure: ctx.current.failure);
    applyAsked(ctx);
  }

  Stream<Applied> retried(Object? _) async* {
    spent = false;
    final config = ctx.read(plan)?.config;
    if (!ctx.read(active) || config == null) {
      return;
    }
    if (ctx.current.failure != null && attempts == 0) {
      settled();
      applyAsked(ctx);
      return;
    }
    if (attempts > 0 && await tunnel(ctx).running() == null) {
      yield* attempt();
    }
  }

  ctx
    ..on(ctx.dispose, (_) async* {
      backstop?.cancel();
      silence?.cancel();
    })
    ..on(plan, apply, concurrency: Concurrency.queue)
    ..on(
      applyAsked,
      (_) => apply(ctx.read(plan)),
      concurrency: Concurrency.queue,
    )
    ..on(active, (on) async* {
      settled();
      spent = false;
      silence?.cancel();
      silence = null;
      attempts = 0;
      starting = false;
      started = false;
      restarting();
      yield const Applied();
      if (on) {
        applyAsked(ctx);
      }
    })
    ..on(links, (alive) async* {
      watched(alive);
    })
    ..on(restartDue, (reason) async* {
      final config = ctx.read(plan)?.config;
      if (!ctx.read(active) || config == null) {
        return;
      }
      if (ctx.current.failure != null && attempts == 0) {
        applyAsked(ctx);
        return;
      }
      if (attempts > 0) {
        yield* attempt();
        return;
      }
      yield* restartNow(reason);
    }, concurrency: Concurrency.drop)
    ..on(networkChanged, retried, concurrency: Concurrency.drop)
    ..on(systemRead, retried, concurrency: Concurrency.drop)
    ..on(deviceWoke, retried, concurrency: Concurrency.drop)
    ..on(tunnelRead, (running) async* {
      spent = false;
      final config = ctx.read(plan)?.config;
      if (!ctx.read(active) || config == null) {
        return;
      }
      if (running.digest == config.digest) {
        if (attempts > 0) {
          note(
            ctx,
            "follow",
            "the tunnel is back after $attempts "
                "${attempts == 1 ? "attempt" : "attempts"}",
          );
          attempts = 0;
          starting = false;
          settled();
          restarting();
          tunnelStarted(ctx);
        }
        return;
      }
      if (running.digest != null) {
        if (running.digest != ctx.current.config?.digest) {
          note(
            ctx,
            "follow",
            "the tunnel runs another configuration: applying again",
          );
          yield const Applied();
          applyAsked(ctx);
        }
        return;
      }
      if (ctx.current.config == null || starting) {
        return;
      }
      yield* attempt();
    }, concurrency: Concurrency.drop);
  applyAsked(ctx);
  return const Applied();
}, debugLabel: "applied");

extension ConfigDigest on String {
  String get digest => sha256.convert(utf8.encode(this)).toString();
}
