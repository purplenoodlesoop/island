import "dart:async";
import "dart:convert";

import "package:caffeine/caffeine.dart";
import "package:flutter/widgets.dart";
import "package:flutter_foreground_task/flutter_foreground_task.dart";
import "package:island/follow/follower.dart";
import "package:island/follow/keys.dart";
import "package:island/follow/local.dart";
import "package:island/follow/streams.dart";
import "package:island/follow/wake.dart";
import "package:island/island/model/status.dart";
import "package:island/island/store/sampler.dart";
import "package:island/logs/store/shipping.dart";
import "package:island/ssh/store/ssh_store.dart";
import "package:island/update/store/updating.dart";
import "package:island_tunnel/island_tunnel.dart";
import "package:molt/molt.dart";

@pragma("vm:entry-point")
void followTask() {
  WidgetsFlutterBinding.ensureInitialized();
  FlutterForegroundTask.setTaskHandler(FollowTask());
}

class FollowTask extends TaskHandler {
  final _scope = Scope(overrides: updatesItself ? updatesInService : {});
  final _shown = <StreamSubscription<Object?>>[];

  @override
  Future<void> onStart(DateTime timestamp, TaskStarter starter) async {
    if (!await const IslandTunnel().wanted()) {
      await const IslandTunnel().log(
        "follow",
        "the background task started (${starter.name}) while island is off: "
            "stopping it",
      );
      await FlutterForegroundTask.stopService();
      return;
    }
    _scope
      ..read(active)
      ..read(linkSampler)
      ..read(wakeChain)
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
    _shown.addAll([
      _scope.stream(plan).listen((_) => unawaited(_report())),
      _scope.stream(applied).listen((_) => unawaited(_report())),
      _scope.stream(pairing).listen((_) => unawaited(_report())),
      _scope.stream(restart).listen((_) => unawaited(_report())),
    ]);
    activeSet(_scope, true);
    followStarted(_scope);
    if (updatesItself) {
      _scope.read(update);
    }
  }

  @override
  void onRepeatEvent(DateTime timestamp) {}

  @override
  void onReceiveData(Object data) {
    if (data == Status.asked) {
      sampleAsked(_scope);
      unawaited(_report());
    }
  }

  Future<void> _report() async {
    final current = _scope.read(plan);
    if (current != null) {
      final message = current.message(
        failure: _scope.read(applied).failure,
        pairing: _scope.read(pairing),
        restart: _scope.read(restart),
      );
      FlutterForegroundTask.sendDataToMain(message);
      await FlutterForegroundTask.saveData(
        key: Status.savedAs,
        value: jsonEncode(message),
      );
    }
  }

  @override
  Future<void> onDestroy(DateTime timestamp, bool isTimeout) async {
    for (final shown in _shown) {
      await shown.cancel();
    }
    _scope.dispose();
  }
}
