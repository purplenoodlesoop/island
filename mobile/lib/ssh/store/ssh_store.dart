import "dart:async";
import "dart:io";

import "package:caffeine/caffeine.dart";
import "package:island/follow/follower.dart";
import "package:island/follow/local.dart";
import "package:island/island/store/sampler.dart";
import "package:island/ssh/model/ssh_layout.dart";
import "package:island/ssh/model/termux.dart";
import "package:island/ssh/ssh_access.dart";
import "package:island/ssh/termux_access.dart";

final sshAsked = Event<void>();

const _afterFailure = Duration(hours: 1);

final sshAccess = Store<TermuxMissing?>.accum((ctx) {
  Timer? renewal;
  // Access follows the roster (which is what revokes), an approval, the
  // tunnel's start, a wake and a network change. By itself only the certificate
  // comes due, at half its life, and what failed is tried again.
  void again(Duration wait) {
    renewal?.cancel();
    renewal = Timer(
      wait.isNegative ? _afterFailure : wait,
      () => sshAsked(ctx),
    );
  }

  ctx
    ..on(ctx.dispose).run((_) => renewal?.cancel())
    ..on(trusted).run((_) => sshAsked(ctx))
    ..on(tunnelStarted).run((_) => sshAsked(ctx))
    ..on(networkChanged).run((_) => sshAsked(ctx))
    ..on(deviceWoke).run((_) => sshAsked(ctx))
    ..on(approved).run((yes) {
      if (yes) {
        sshAsked(ctx);
      }
    })
    ..on(sshAsked).drop((_) async* {
      renewal?.cancel();
      final at = ctx.read(deployment);
      if (at == null || !ctx.read(approved)) {
        return;
      }
      try {
        if (Platform.isAndroid) {
          final kept = await TermuxAccess.through(
            tunnel(ctx),
            at,
          ).keep(DateTime.now());
          if (kept.line case final String line) {
            note(ctx, "ssh", line);
          }
          if (kept.renewAt case final DateTime at) {
            again(at.difference(DateTime.now()));
          }
          yield (_) => kept.missing;
        } else if (Platform.isMacOS && ctx.read(active)) {
          if (Platform.environment["HOME"] case final String home) {
            final kept = await SshAccess(SshLayout.of(home))
                .keep(at, DateTime.now());
            for (final line in kept.lines) {
              note(ctx, "ssh", line);
            }
            if (kept.renewAt case final DateTime at) {
              again(at.difference(DateTime.now()));
            }
          }
        }
      } on Object catch (error) {
        again(_afterFailure);
        note(
          ctx,
          "ssh",
          "SSH access was not renewed: ${described(error)}",
          error: true,
        );
      }
    });
  sshAsked(ctx);
  return null;
});
