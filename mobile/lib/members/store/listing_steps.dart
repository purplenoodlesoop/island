import "package:caffeine/caffeine.dart";
import "package:fast_immutable_collections/fast_immutable_collections.dart";
import "package:fixnum/fixnum.dart";
import "package:flutter/services.dart";
import "package:grpc/grpc.dart";
import "package:island/follow/follower.dart";
import "package:island/gen/island/v1/island.pbgrpc.dart";
import "package:island/island/edge.dart";
import "package:island/island/model/deployment.dart";
import "package:island/island/model/network.dart";
import "package:island/lock/model/roster_check.dart";
import "package:island/members/model/listing.dart";
import "package:island/members/store/calls.dart";
import "package:island/members/store/lock.dart";

const listingUnsigned = "This device can't approve yet.";
const listingWaiting = "Waiting for your fingerprint or Touch ID…";
const listingSaved =
    "Saved. It takes effect once a second device that can approve "
    "confirms it.";

extension ListingSteps on StoreAcc<Listing> {
  Stream<Listing> listed([String? problem, String? detail]) async* {
    try {
      final response = await island(
        (client) => client.members(MembersRequest()),
      );
      if (response.hasRoster()) {
        rosterHeard(this, response.roster);
      }
      final held = read(deployment);
      final built = await const Edge().bakedOffer();
      final offered = [
        for (final bytes in response.offeredNetworks)
          ?DeploymentNetwork.decoded(bytes),
      ].where((each) => held == null || !each.sameContent(held));
      if (built != null && !offered.any((each) => each.sameContent(built))) {
        try {
          await island(
            (client) => client.offerNetwork(
              OfferNetworkRequest(network: built.encoded),
            ),
          );
        } on Object catch (_) {}
      }
      final proposal = response.hasProposal() ? response.proposal : null;
      final roster = read(trusted)?.roster;
      yield Listing.listed(
        members: response.members.toIList(),
        offered: response.offeredLockKeys.toIList(),
        networks:
            [
                  if (built != null)
                    NetworkOffer(network: built, fromBuild: true),
                  for (final each in offered)
                    if (built == null || !each.sameContent(built))
                      NetworkOffer(network: each, fromBuild: false),
                ]
                .where(
                  (offer) => !(proposal?.hides(offer.network, roster) ?? false),
                )
                .toIList(),
        slots: response.limitedSlots.toIList(),
        proposal: proposal,
        problem: problem,
        detail: detail,
      );
    } on GrpcError catch (error) {
      yield Listing.failed(error.message ?? error.codeName);
    } on Object catch (error) {
      yield Listing.failed("$error");
    }
  }

  Listing busy(String what) => switch (current) {
    final ListingListed listed => listed.copyWith(
      working: what,
      problem: null,
      detail: null,
    ),
    final other => other,
  };

  Stream<Listing> submitted(SignedRoster signed) async* {
    yield busy("Saving the change…");
    final at = read(deployment);
    String? home;
    if (at != null) {
      try {
        await Edge.deliver(at, signed);
      } on GrpcError catch (error) {
        home = error.code == StatusCode.failedPrecondition
            ? "refused"
            : "unreachable";
      } on Object catch (_) {
        home = "unreachable";
      }
    }
    try {
      await island((client) => client.sign(SignRequest(roster: signed)));
    } on GrpcError catch (error) {
      if (error.code == StatusCode.failedPrecondition &&
          (error.message ?? "").contains("second trusted device")) {
        yield* listed(listingSaved);
        return;
      }
      if (home != null) {
        yield* listed("The change was not saved.", error.message);
        return;
      }
    }
    rosterHeard(this, signed);
    yield* listed(switch (home) {
      "refused" => "Home refused this change. Nothing changed there.",
      "unreachable" => "Home was not reached. It picks the change up later.",
      _ => null,
    });
  }

  Stream<Listing> signing(
    String reason,
    void Function(Roster next, LockKey mine) change, {
    Deployment? network,
  }) async* {
    yield busy("Asking home for the current list…");
    final mine = read(ownLock);
    final at = read(deployment);
    if (mine == null || at == null || !read(canSign)) {
      yield* listed(listingUnsigned);
      return;
    }
    final SignedRoster? held;
    try {
      held = await homeRoster(at);
    } on Object catch (error) {
      yield* listed("Can't reach home right now. Try again soon.", "$error");
      return;
    }
    final base = held == null ? null : Roster.fromBuffer(held.roster);
    final next = base == null
        ? Roster(lockKeys: at.genesis)
        : Roster.fromBuffer(base.writeToBuffer());
    change(next, mine);
    final carried = network?.following(at).encoded;
    next
      ..version = (base?.version ?? Int64.ZERO) + 1
      ..previous = held == null
          ? const <int>[]
          : SignedRosterCheck.digest(held.roster);
    if (carried != null) {
      next.network = carried.networkDigest;
    }
    if (!next.wellFormed(network ?? at)) {
      yield* listed("Home would refuse this change, so it was not made.");
      return;
    }
    yield busy(listingWaiting);
    final bytes = next.writeToBuffer();
    try {
      final signature = await tunnel(this)
          .lockSign(SignedRosterCheck.signedBytes(bytes), reason);
      yield* submitted(
        SignedRoster(
          roster: bytes,
          signer: mine.fingerprint,
          ed25519Signature: signature.ed25519,
          mlDsaSignature: signature.mlDsa,
          network: carried,
        ),
      );
    } on PlatformException catch (error) {
      yield* listed("Not approved.", error.message ?? error.code);
    }
  }
}
