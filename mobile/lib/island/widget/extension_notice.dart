import "package:flutter_caffeine/flutter_caffeine.dart";
import "package:island/app/details.dart";
import "package:island/app/name.dart";
import "package:island/follow/follower.dart";
import "package:island/island/model/status.dart";
import "package:island/island/store/extension.dart";
import "package:island/island/store/following.dart";
import "package:island_tunnel/island_tunnel.dart";
import "package:material_ui/material_ui.dart";

typedef ExtensionWording = ({String label, String headline, String? body});

extension ExtensionNoticeContext on BuildContext {
  ExtensionState? get extensionShown {
    final read = state(systemExtension);
    return switch ((read?.phase, state(following))) {
      (ExtensionPhase.approval, _) => read,
      (ExtensionPhase.activating, StatusWorking()) => read,
      (ExtensionPhase.failed, StatusStopped()) => read,
      _ => null,
    };
  }
}

extension ExtensionWords on ExtensionState {
  ExtensionWording get words => switch (phase) {
    ExtensionPhase.approval => (
      label: "Waiting",
      headline: "Allow $appName in System Settings",
      body:
          "macOS asks once before $appName adds its network extension. Open "
          "System Settings, allow $appName there, and $appName goes on by "
          "itself.",
    ),
    ExtensionPhase.activating => (
      label: "One moment",
      headline: "Adding $appName's network extension",
      body: null,
    ),
    ExtensionPhase.failed => (
      label: "Off",
      headline: "$appName's network extension couldn't be added",
      body: reason ?? "macOS did not add it. Turn $appName on to try again.",
    ),
    ExtensionPhase.idle ||
    ExtensionPhase.ready => (label: "", headline: "", body: null),
  };
}

class ExtensionMore extends StatelessWidget {
  const ExtensionMore(this.shown, {super.key});

  final ExtensionState shown;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      if (shown.phase == ExtensionPhase.approval)
        Padding(
          padding: const EdgeInsets.only(top: 12),
          child: OutlinedButton(
            onPressed: () => Caffeine.of(context).read(tunnel).openApproval(),
            child: const Text("Open System Settings"),
          ),
        ),
      if (shown.detail case final String detail) Details(detail),
    ],
  );
}

class ExtensionNotice extends StatelessWidget {
  const ExtensionNotice({super.key});

  @override
  Widget build(BuildContext context) {
    final shown = context.state(systemExtension);
    if (shown == null || shown.phase != ExtensionPhase.approval) {
      return const SizedBox.shrink();
    }
    final words = shown.words;
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(words.headline, style: Theme.of(context).textTheme.titleMedium),
          if (words.body case final String body)
            Text(
              body,
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
          ExtensionMore(shown),
        ],
      ),
    );
  }
}
