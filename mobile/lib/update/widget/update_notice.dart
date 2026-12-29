import "dart:io";

import "package:flutter_caffeine/flutter_caffeine.dart";
import "package:island/app/details.dart";
import "package:island/app/name.dart";
import "package:island/update/store/updating.dart";
import "package:material_ui/material_ui.dart";
import "package:molt/molt.dart";

/// The next version, once there is one. A search that found nothing or failed
/// is nobody's concern; a failure is shown to the one who tapped.
class UpdateNotice extends StatelessWidget {
  const UpdateNotice({super.key});

  @override
  Widget build(BuildContext context) => updatesAt.isEmpty
      ? const SizedBox.shrink()
      : switch (context.state(update)) {
          Available(:final release) => _Offer(release),
          Fetching(:final progress) => _Line(
            "Downloading the update, ${(progress * 100).round()} %",
          ),
          Installing() => const _Line("Installing the update…"),
          Failed(:final error) when context.state(tapped) => _Failure(error),
          Current() || Failed() => const SizedBox.shrink(),
        };
}

class _Offer extends StatelessWidget {
  const _Offer(this.release);

  final Release release;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 12),
    child: Align(
      alignment: Alignment.centerLeft,
      child: OutlinedButton(
        onPressed: () {
          context
            ..fire(updateTapped, null)
            ..fire(updateWanted, null);
        },
        child: Text(
          Platform.isMacOS
              ? "Relaunch to update"
              : "Update to ${release.version}",
        ),
      ),
    ),
  );
}

class _Line extends StatelessWidget {
  const _Line(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 12),
    child: Text(
      text,
      style: Theme.of(context).textTheme.bodyMedium
          ?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant),
    ),
  );
}

class _Failure extends StatelessWidget {
  const _Failure(this.error);

  final Object error;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      const _Line(
        "The update was not installed. $appName looks for it again within half "
        "an hour.",
      ),
      Details("$error"),
    ],
  );
}
