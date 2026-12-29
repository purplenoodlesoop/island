import "dart:async";
import "dart:io";
import "dart:typed_data";

import "package:caffeine/caffeine.dart";
import "package:island/update/store/calm.dart";
import "package:molt/molt.dart";

// Where the files of updates are, which the build passes as a --dart-define.
// ignore: do_not_use_environment
const updateFiles = String.fromEnvironment("ISLAND_UPDATES");

// Which service tells of them, for this app: another --dart-define.
// ignore: do_not_use_environment
const updateLine = String.fromEnvironment("ISLAND_UPDATE_LINE");
const updatesItself = updateFiles != "" && updateLine != "";

/// The owner tapped, and does not have to be away for it.
final updateTapped = Event<void>();

final tapped = Store<bool>.accum((ctx) {
  ctx
    ..on(updateTapped).set((_) => true)
    ..on(update).parallel((now) async* {
      if (now is Available || now is Current) {
        yield (_) => false;
      }
    });
  return false;
});

/// Asks once more when the release is here: by then the network may have
/// changed, or somebody may have come back to the Mac.
class CalmInstaller extends Installer {
  const CalmInstaller({
    required this.isTapped,
    required this.isCalm,
    required this.calmComes,
  });

  final bool Function() isTapped;
  final bool Function() isCalm;
  final Future<bool> Function() calmComes;

  @override
  Future<bool> unattended() async => isCalm() && await super.unattended();

  @override
  Future<bool> install(Uint8List document, File file) async =>
      await (isTapped() ? calmComes() : unattended()) &&
      await super.install(document, file);
}

/// How long somebody who tapped waits for calm.
const _patience = Duration(minutes: 2);

Set<StoreOverride> get updates => {
  updateFeed.overrideWith(
    Store.accum(
      (_) => Feed(
        push: Uri.parse("$updateLine/${Platform.operatingSystem}"),
        files: Uri.parse(updateFiles),
      ),
    ),
  ),
  if (Platform.isMacOS) ...onAMac,
  update,
};

/// The app holds the Mac's tunnel, and its successor replaces the network
/// extension: it changes places only while nothing about the connection moves.
Set<StoreOverride> get onAMac => {
  updateFree.overrideWith(calm),
  updateInstaller.overrideWith(
    Store.accum((ctx) {
      Completer<bool>? awaited;
      ctx.on(calmForTap).run((isCalm) {
        if (isCalm) {
          awaited?.complete(true);
          awaited = null;
        }
      });
      return CalmInstaller(
        isTapped: () => ctx.read(tapped),
        isCalm: () => ctx.read(calm),
        calmComes: () async =>
            ctx.read(calmForTap) ||
            await (awaited ??= Completer()).future.timeout(
              _patience,
              onTimeout: () => false,
            ),
      );
    }),
  ),
};
