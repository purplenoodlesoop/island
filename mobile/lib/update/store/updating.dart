import "dart:io";
import "dart:typed_data";

import "package:caffeine/caffeine.dart";
import "package:island/update/store/calm.dart";
import "package:molt/molt.dart";

// The build tasks pass ISLAND_UPDATES as a --dart-define.
// ignore: do_not_use_environment
const updatesAt = String.fromEnvironment("ISLAND_UPDATES");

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
  const CalmInstaller(this._free);

  final Future<bool> Function() _free;

  @override
  Future<bool> install(Uint8List document, File file) async =>
      await _free() && await super.install(document, file);
}

const _unasked = Duration(minutes: 2);
const _asked = Duration(seconds: 10);
const _patience = Duration(minutes: 2);

Set<StoreOverride> get updates => {
  updateFeed.overrideWith(
    Store.accum(
      (_) =>
          Feed(Uri.parse("$updatesAt/update-${Platform.operatingSystem}.txt")),
    ),
  ),
  if (Platform.isMacOS) ...onAMac,
  update,
};

/// The app holds the Mac's tunnel, and its successor replaces the network
/// extension: it changes places only while nothing about the connection moves.
Set<StoreOverride> get onAMac => {
  updateUnattended.overrideWith(
    Store.accum(
      (ctx) =>
          () async =>
              ctx.calmFor(_unasked) && await updateInstaller(ctx).unattended(),
    ),
  ),
  updateInstaller.overrideWith(
    Store.accum(
      (ctx) => CalmInstaller(() async {
        if (!ctx.read(tapped)) {
          return updateUnattended(ctx)();
        }
        final until = DateTime.now().add(_patience);
        while (!ctx.calmFor(_asked)) {
          if (DateTime.now().isAfter(until)) {
            return false;
          }
          await Future<void>.delayed(const Duration(seconds: 1));
        }
        return true;
      }),
    ),
  ),
};
