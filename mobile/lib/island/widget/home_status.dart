import "package:flutter_caffeine/flutter_caffeine.dart";
import "package:island/app/name.dart";
import "package:island/app/theme.dart";
import "package:island/follow/follower.dart";
import "package:island/island/model/heard.dart";
import "package:island/island/model/status.dart";
import "package:island/island/store/following.dart";
import "package:island/island/widget/extension_notice.dart";
import "package:island/island/widget/leave.dart";
import "package:island/island/widget/power_switch.dart";
import "package:island/lock/model/roster_check.dart";
import "package:island_tunnel/island_tunnel.dart";
import "package:material_ui/material_ui.dart";

class HomeStatus extends StatelessWidget {
  const HomeStatus({super.key});

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final waiting = context.state(approved) ? null : context.state(ownKey);
    final shown = context.state(system);
    if (context.extensionShown case final ExtensionState extension) {
      final words = extension.words;
      return _Shown(
        dot: extension.phase == ExtensionPhase.activating
            ? colors.onSurfaceVariant
            : colors.tertiary,
        label: words.label,
        body: Text([words.headline, ?words.body].join("\n")),
        more: ExtensionMore(extension),
      );
    }
    return switch ((context.state(following), waiting)) {
      (StatusStopped(), _) when shown != null && shown.up => _Shown(
        dot: colors.onSurfaceVariant,
        label: "Off",
        body: Text(
          "The system still shows $appName's tunnel ${shown.name}. "
          "$appName is taking it down.",
        ),
      ),
      (StatusStopped(), _) => _Shown(
        dot: colors.onSurfaceVariant,
        label: "Off",
        body: const Text("Turn it on to reach your devices."),
      ),
      (StatusWorking(), _) => _Shown(
        dot: colors.onSurfaceVariant,
        label: "One moment",
      ),
      (final StatusRunning running, _)
          when shown == TunnelState.disconnected ||
              shown == TunnelState.disconnecting =>
        _Shown(
          dot: colors.tertiary,
          label: running.starting ? "Starting" : "Down",
          body: Text(running.down),
          more: _Trouble(running),
        ),
      (StatusRunning(), final String own) => _Shown(
        dot: colors.tertiary,
        label: "Waiting",
        body: Text.rich(
          TextSpan(
            children: [
              const TextSpan(text: "This device shows "),
              TextSpan(
                text: own.keyFingerprint,
                style: TextStyle(
                  fontWeight: FontWeight.w600,
                  color: colors.onSurface,
                ),
              ),
              const TextSpan(
                text:
                    ". On a device that's already in, open Your devices "
                    "and approve it there.",
              ),
            ],
          ),
        ),
        more: const LeaveButton(),
      ),
      (final StatusRunning running, _) when running.home => _Shown(
        dot: colors.primary,
        label: "On",
        more: _Trouble(running),
      ),
      (final StatusRunning running, _)
          when !running.seen && running.failure == null =>
        _Shown(
          dot: colors.onSurfaceVariant,
          label: "Connecting",
          more: _Trouble(running),
        ),
      (final StatusRunning running, _) => _Shown(
        dot: colors.tertiary,
        label: "Reconnecting",
        body: const Text("$appName keeps trying on its own. Nothing to do."),
        more: _Trouble(running),
      ),
    };
  }
}

extension on StatusRunning {
  String get down {
    if (starting) {
      return "$appName is starting it again, attempt $attempt.";
    }
    final wait = DateTime.fromMillisecondsSinceEpoch(
      retryAt,
    ).difference(DateTime.now()).inSeconds;
    if (attempt > 0 && failure != null) {
      if (retryAt == 0) {
        return "island could not start it. It tries again when the network "
            "changes or the device wakes.";
      }
      return wait > 0
          ? "$appName could not start it. It tries again in $wait s."
          : "$appName could not start it and tries again in a moment.";
    }
    return "The system stopped $appName's tunnel.";
  }
}

class _Shown extends StatelessWidget {
  const _Shown({required this.dot, required this.label, this.body, this.more});

  final Color dot;
  final String label;
  final Widget? body;
  final Widget? more;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            DecoratedBox(
              decoration: BoxDecoration(color: dot, shape: BoxShape.circle),
              child: const SizedBox.square(dimension: 10),
            ),
            const SizedBox(width: 10),
            Text(
              label,
              style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w500,
                color: dot,
              ),
            ),
          ],
        ),
        const SizedBox(height: 16),
        const PowerSwitch(),
        if (body case final Widget shown) ...[
          const SizedBox(height: 10),
          DefaultTextStyle.merge(
            style: text.bodyLarge?.copyWith(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
            child: shown,
          ),
        ],
        ?more,
      ],
    );
  }
}

class _Trouble extends StatelessWidget {
  const _Trouble(this.running);

  final StatusRunning running;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final last = running.hubHeard.ago;
    final problems = [
      if (running.failure case final String failure)
        (
          "The tunnel couldn't be set up. $appName tries again in a few "
              "seconds.",
          failure,
        ),
      if (running.pairing case final String pairing)
        (
          "Traffic to home waits until this device and home agree a key.",
          pairing,
        ),
      if (running.hub == null)
        (
          "Home's public address isn't known yet.",
          "no signed directory from home has arrived through the edge",
        ),
      if (!running.home && running.seen)
        (
          "No handshake with home for a while.",
          "last handshake ${last ?? "never"} with ${running.hub ?? "home"}",
        ),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final (plain, technical) in problems)
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 2,
              children: [
                Text(
                  plain,
                  style: TextStyle(
                    fontSize: 14,
                    height: 1.5,
                    color: colors.tertiary,
                  ),
                ),
                SelectableText(
                  technical,
                  style: monospace.copyWith(
                    height: 1.5,
                    color: colors.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}
