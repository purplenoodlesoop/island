import "dart:io";
import "dart:math";
import "dart:typed_data";

import "package:caffeine/caffeine.dart";
import "package:grpc/grpc.dart";
import "package:island/app/name.dart";
import "package:island/follow/follower.dart";
import "package:island/island/edge.dart";
import "package:island/island/model/held.dart";
import "package:island/island/model/keys.dart";
import "package:island/island/model/plan.dart";
import "package:island/island/store/following.dart";
import "package:island/join/model/joining.dart";

const joinAsked = Event<JoinForm>(debugLabel: "joinAsked");
const inviteUnreadable = Event<void>(debugLabel: "inviteUnreadable");

const _refused = "Couldn't join. Make a new code and try again.";

final edge = Store<Edge>.accum((_) => const Edge(), debugLabel: "edge");

final joining = Store<Joining>.accum((ctx) {
  ctx
    ..on(inviteUnreadable, (_) async* {
      yield const Joining.failed(JoinRefused.unreadable);
    })
    ..on(joinAsked, (form) async* {
      yield const Joining.working();
      try {
        final device = tunnel(ctx);
        final (:at, :fetched) = await edge(ctx).target(form.invitation);
        final pair = await device.keyPair();
        final kem = await device.kemKeyPair();
        final membership = await edge(ctx).enrol(
          device,
          form.invitation.request(name: form.name, publicKey: pair.public)
            ..kemPublicKey = kem.public,
          at,
        );
        final secret = await device.kemDecapsulate(
          kem.handle,
          Uint8List.fromList(membership.kemCiphertext),
        );
        final edgeKey = secret.enrolledEdge;
        membership
          ..edge.presharedKey = edgeKey
          ..hub.presharedKey = Random.secure().throwawayKey
          ..clearKemCiphertext();
        if (fetched != null) {
          await keeper(ctx).keepNetwork(fetched);
        }
        await keeper(ctx).keep(pair.private, membership, edgeKey);
        if (!await device.prepare()) {
          yield Joining.failed(
            Platform.isMacOS
                ? "macOS didn't add $appName's network extension. Try again."
                : "Android didn't allow the VPN. Try again to allow it.",
          );
          return;
        }
        final planned = membership.plan(pair.private, at);
        if (planned == null) {
          yield const Joining.failed(
            "This app doesn't match your island. Install the latest one.",
          );
          return;
        }
        await device.apply(planned.config, edge: at.edgeAddress);
        heldChanged(
          ctx,
          Held.member(
            privateKey: pair.private,
            membership: membership,
            edgeBase: edgeKey,
          ),
        );
        deploymentAsked(ctx);
        followAsked(ctx);
        yield const Joining.idle();
      } on JoinRefused catch (refusal) {
        yield Joining.failed(refusal.problem);
      } on GrpcError catch (error) {
        yield Joining.failed(_refused, detail: error.message ?? error.codeName);
      } on Object catch (error) {
        yield Joining.failed(_refused, detail: "$error");
      }
    }, concurrency: Concurrency.drop);
  return const Joining.idle();
}, debugLabel: "joining");
