import "package:caffeine/caffeine.dart";
import "package:flutter/services.dart";
import "package:flutter/widgets.dart";
import "package:grpc/grpc.dart";
import "package:island/follow/follower.dart";
import "package:island/gen/island/v1/island.pbgrpc.dart";
import "package:island/island/model/deployment.dart";
import "package:island/lock/model/roster_check.dart";
import "package:island/members/model/listing.dart";
import "package:island/members/store/calls.dart";
import "package:island/members/store/listing_steps.dart";
import "package:island/members/store/lock.dart";
import "package:island/members/store/proposal_steps.dart";

const rosterAsked = Event<void>(debugLabel: "rosterAsked");
const approveAsked = Event<Member>(debugLabel: "approveAsked");
const removeAsked = Event<Admitted>(debugLabel: "removeAsked");
const renameAsked = Event<({Admitted member, String name})>(
  debugLabel: "renameAsked",
);
const dismissAsked = Event<Member>(debugLabel: "dismissAsked");
const trustAsked = Event<LockKey>(debugLabel: "trustAsked");
const networkTrustAsked = Event<Deployment>(debugLabel: "networkTrustAsked");
const lockOfferAsked = Event<String>(debugLabel: "lockOfferAsked");
const countersignAsked = Event<SignedRoster>(debugLabel: "countersignAsked");
const rosterSigned = Event<SignedRoster>(debugLabel: "rosterSigned");

final renameField = Store<TextEditingController>.accum((ctx) {
  final controller = TextEditingController();
  ctx.on(ctx.dispose, (_) async* {
    controller.dispose();
  });
  return controller;
}, debugLabel: "renameField");

final listing = Store<Listing>.accum((ctx) {
  ctx
    ..on(rosterAsked, (_) => ctx.listed(), concurrency: Concurrency.restart)
    ..on(trusted, (_) => ctx.listed(), concurrency: Concurrency.restart)
    ..on(
      approveAsked,
      (member) =>
          ctx.signing("Let ${member.name} join your island", (next, mine) {
            next.members.add(
              Admitted(
                name: member.name,
                publicKey: member.publicKey,
                address: member.address,
                approvedBy: mine.fingerprint,
              ),
            );
          }),
      concurrency: Concurrency.queue,
    )
    ..on(
      removeAsked,
      (member) => ctx.signing("Remove ${member.name} from your island", (
        next,
        _,
      ) {
        next.members.removeWhere((each) => each.publicKey == member.publicKey);
      }),
      concurrency: Concurrency.queue,
    )
    ..on(
      renameAsked,
      (asked) => ctx.signing(
        "Rename ${asked.member.name} to ${asked.name}",
        (next, _) => next.rename(asked.member.publicKey, asked.name),
      ),
      concurrency: Concurrency.queue,
    )
    ..on(
      trustAsked,
      (key) => ctx.signing("Let ${key.named} approve devices", (next, _) {
        if (key.recovery) {
          next.lockKeys.removeWhere((each) => each.recovery);
        }
        next.lockKeys.add(key);
      }),
      concurrency: Concurrency.queue,
    )
    ..on(networkTrustAsked, ctx.networkTrusted, concurrency: Concurrency.queue)
    ..on(rosterSigned, ctx.submitted, concurrency: Concurrency.queue)
    ..on(countersignAsked, ctx.countersigned, concurrency: Concurrency.queue)
    ..on(dismissAsked, (member) async* {
      yield ctx.busy("Turning ${member.name} away…");
      try {
        await ctx.island(
          (client) =>
              client.dismiss(DismissRequest(publicKey: member.publicKey)),
        );
      } on Object catch (error) {
        yield* ctx.listed("${member.name} is still waiting.", "$error");
        return;
      }
      yield* ctx.listed();
    }, concurrency: Concurrency.queue)
    ..on(lockOfferAsked, (name) async* {
      yield ctx.busy("Getting this device ready to approve…");
      try {
        final made = await tunnel(ctx).lockCreate();
        ownLockAsked(ctx);
        await ctx.island(
          (client) => client.offerLockKey(
            OfferLockKeyRequest(
              key: LockKey(
                name: name,
                ed25519: made.ed25519,
                mlDsa: made.mlDsa,
              ),
            ),
          ),
        );
      } on PlatformException catch (error) {
        yield* ctx.listed(
          "This device can't approve.",
          error.message ?? error.code,
        );
        return;
      } on GrpcError catch (error) {
        yield* ctx.listed(
          "This device can't approve.",
          error.message ?? error.codeName,
        );
        return;
      }
      yield* ctx.listed();
    }, concurrency: Concurrency.drop);
  rosterAsked(ctx);
  return const Listing.loading();
}, debugLabel: "listing");
