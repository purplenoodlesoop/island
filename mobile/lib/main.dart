import "package:flutter/widgets.dart";
import "package:flutter_foreground_task/flutter_foreground_task.dart";
import "package:island/app/app.dart";
import "package:island/app/name.dart";
import "package:island/update/store/updating.dart";

@pragma("vm:entry-point")
void updateUnseen() => receiveUpdate();

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  FlutterForegroundTask.initCommunicationPort();
  FlutterForegroundTask.init(
    androidNotificationOptions: AndroidNotificationOptions(
      channelId: "island",
      channelName: appName,
    ),
    iosNotificationOptions: const IOSNotificationOptions(),
    foregroundTaskOptions: ForegroundTaskOptions(
      eventAction: ForegroundTaskEventAction.nothing(),
      autoRunOnBoot: true,
      autoRunOnMyPackageReplaced: true,
      allowWifiLock: true,
    ),
  );
  runApp(const IslandApp());
}
