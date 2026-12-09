import "dart:io";

import "package:caffeine/caffeine.dart";
import "package:flutter_foreground_task/flutter_foreground_task.dart";
import "package:island/app/name.dart";
import "package:island/follow/follower.dart";
import "package:island/follow/keys.dart";
import "package:island/follow/local.dart";
import "package:island/follow/streams.dart";
import "package:island/follow/task.dart";
import "package:island/follow/wake.dart";
import "package:island/island/model/held.dart";
import "package:island/island/model/status.dart";
import "package:island/island/store/sampler.dart";
import "package:island/logs/store/shipping.dart";
import "package:island/ssh/store/ssh_store.dart";
import "package:island_tunnel/island_tunnel.dart";

const followAsked = Event<void>(debugLabel: "followAsked");
const followStopped = Event<void>(debugLabel: "followStopped");
const leaveAsked = Event<void>(debugLabel: "leaveAsked");
const statusReceived = Event<Object>(debugLabel: "statusReceived");
const statusAsked = Event<void>(debugLabel: "statusAsked");
const systemAsked = Event<void>(debugLabel: "systemAsked");

final system = Store<TunnelState?>.accum((ctx) {
  ctx
    ..read(linkSampler)
    ..on(systemAsked, (_) async* {
      try {
        systemRead(ctx, (state: await tunnel(ctx).state()));
      } on Object catch (error) {
        note(ctx, "follow", "reading the system's tunnel: ${described(error)}");
      }
    }, concurrency: Concurrency.drop)
    ..on(statusAsked, (_) async* {
      systemAsked(ctx);
    })
    ..on(deviceWoke, (_) async* {
      systemAsked(ctx);
    })
    ..on(tunnelRead, (_) async* {
      systemAsked(ctx);
    })
    ..on(systemRead, (read) async* {
      final state = read.state;
      yield state;
      try {
        if (state != null && state.up && !await tunnel(ctx).wanted()) {
          note(
            ctx,
            "follow",
            "the system shows the tunnel ${state.name} while island is off: "
                "stopping it",
          );
          await tunnel(ctx).down();
          systemAsked(ctx);
        }
      } on Object catch (error) {
        note(ctx, "follow", "reading the system's tunnel: ${described(error)}");
      }
    }, concurrency: Concurrency.queue);
  systemAsked(ctx);
  return null;
}, debugLabel: "system");

final following = Store<Status>.accum((ctx) {
  void received(Object data) => statusReceived(ctx, data);
  final inProcess = !Platform.isAndroid;
  if (!inProcess) {
    FlutterForegroundTask.addTaskDataCallback(received);
  }
  ctx.read(linkSampler);
  var none = false;
  var on = false;
  void shown() {
    final current = ctx.read(plan);
    if (on && inProcess && current != null) {
      statusReceived(
        ctx,
        current.message(
          failure: ctx.read(applied).failure,
          pairing: ctx.read(pairing),
          restart: ctx.read(restart),
        ),
      );
    }
  }

  ctx
    ..on(ctx.dispose, (_) async* {
      if (!inProcess) {
        FlutterForegroundTask.removeTaskDataCallback(received);
      }
    })
    ..on(plan, (_) async* {
      shown();
    })
    ..on(applied, (_) async* {
      shown();
    })
    ..on(pairing, (_) async* {
      shown();
    })
    ..on(restart, (_) async* {
      shown();
    })
    ..on(held, (kept) async* {
      if (kept is! HeldMember) {
        none = none || kept is HeldNone;
        return;
      }
      final joined = none;
      none = false;
      if (joined || await tunnel(ctx).wanted()) {
        followAsked(ctx);
      } else {
        note(ctx, "follow", "island starts off, as the owner left it");
      }
    })
    ..on(statusAsked, (_) async* {
      if (!on) {
        return;
      }
      if (inProcess) {
        sampleAsked(ctx);
        shown();
      } else {
        FlutterForegroundTask.sendDataToTask(Status.asked);
      }
    }, concurrency: Concurrency.drop)
    ..on(statusReceived, (data) async* {
      if (on) {
        yield Status.fromMessage(data);
      }
    })
    ..on(followAsked, (_) async* {
      if (ctx.current is! StatusRunning) {
        yield const Status.working("Connecting…");
      }
      if (!inProcess) {
        await FlutterForegroundTask.requestNotificationPermission();
      }
      if (!await tunnel(ctx).prepare()) {
        note(ctx, "follow", "the system did not allow the VPN");
        yield const Status.stopped();
        return;
      }
      await tunnel(ctx).setWanted(on: true);
      on = true;
      if (inProcess) {
        ctx
          ..read(active)
          ..read(linkSampler)
          ..read(wakeChain);
        activeSet(ctx, true);
        ctx
          ..read(streams)
          ..read(applied)
          ..read(ladderClock)
          ..read(kept)
          ..read(rotation)
          ..read(pairing)
          ..read(hubRoster)
          ..read(homeDigest)
          ..read(homeDirectory)
          ..read(sshAccess)
          ..read(logShipping);
        shown();
      } else if (await FlutterForegroundTask.isRunningService) {
        final saved = await FlutterForegroundTask.getData<String>(
          key: Status.savedAs,
        );
        if (saved != null && ctx.current is! StatusRunning) {
          yield Status.saved(saved);
        }
        await FlutterForegroundTask.updateService(callback: followTask);
        FlutterForegroundTask.sendDataToTask(Status.asked);
      } else {
        await FlutterForegroundTask.startService(
          serviceId: 7400,
          notificationTitle: appName,
          notificationText: "Following home",
          callback: followTask,
        );
      }
      sampleAsked(ctx);
    }, concurrency: Concurrency.drop)
    ..on(followStopped, (_) async* {
      yield const Status.working("Disconnecting…");
      on = false;
      await tunnel(ctx).setWanted(on: false);
      activeSet(ctx, false);
      if (!inProcess) {
        await FlutterForegroundTask.stopService();
      }
      await tunnel(ctx).down();
      sampleAsked(ctx);
      yield const Status.stopped();
    }, concurrency: Concurrency.drop);
  ctx.on(leaveAsked, (_) async* {
    yield const Status.working("Leaving the island…");
    on = false;
    await tunnel(ctx).setWanted(on: false);
    activeSet(ctx, false);
    if (!inProcess) {
      await FlutterForegroundTask.stopService();
    }
    await tunnel(ctx).down();
    sampleAsked(ctx);
    await keeper(ctx).forget();
    heldChanged(ctx, const Held.none());
    yield const Status.stopped();
  }, concurrency: Concurrency.drop);
  return const Status.stopped();
}, debugLabel: "following");
