import "package:caffeine/caffeine.dart";
import "package:flutter/services.dart";
import "package:island/follow/follower.dart";
import "package:island/gen/island/v1/island.pbgrpc.dart";
import "package:island/island/model/deployment.dart";
import "package:island/lock/model/roster_check.dart";
import "package:island/members/model/listing.dart";
import "package:island/members/store/calls.dart";
import "package:island/members/store/listing_steps.dart";
import "package:island/members/store/lock.dart";

extension ProposalSteps on StoreAcc<Listing> {
  Stream<Listing> countersigned(SignedRoster proposal) async* {
    yield busy("Checking the change…");
    final mine = read(ownLock);
    final at = read(deployment);
    if (mine == null || at == null || !read(canSign)) {
      yield* listed(listingUnsigned);
      return;
    }
    final checked = await proposal.proposed(
      current: read(trusted)?.signed,
      deployment: at,
      tunnel: tunnel(this),
    );
    if (checked == null || checked.valid.any((key) => key.same(mine))) {
      yield* listed("This change could not be checked, so it was not made.");
      return;
    }
    yield busy(listingWaiting);
    try {
      final signature = await tunnel(this).lockSign(
        SignedRosterCheck.signedBytes(proposal.roster),
        checked.network == null
            ? "Confirm the change to who can approve"
            : "Confirm the change to your island's network",
      );
      yield* submitted(
        proposal.deepCopy()
          ..countersignatures.add(
            Countersignature(
              signer: mine.fingerprint,
              ed25519Signature: signature.ed25519,
              mlDsaSignature: signature.mlDsa,
            ),
          ),
      );
    } on PlatformException catch (error) {
      yield* listed("Not confirmed.", error.message ?? error.code);
    }
  }

  Stream<Listing> networkTrusted(Deployment network) async* {
    yield busy("Asking the edge for changes already waiting…");
    final SignedRoster? waiting;
    try {
      final response = await island(
        (client) => client.members(MembersRequest()),
      );
      waiting = response.hasProposal() ? response.proposal : null;
    } on Object catch (error) {
      yield* listed(
        "Can't reach the edge right now. Try again soon.",
        "$error",
      );
      return;
    }
    final mine = read(ownLock);
    final decided = waiting == null || mine == null
        ? NetworkTrust.signNew
        : waiting.trusting(network, held: read(trusted)?.roster, mine: mine);
    if (decided == NetworkTrust.countersign && waiting != null) {
      yield* countersigned(waiting);
    } else if (decided == NetworkTrust.alreadySigned) {
      yield* listed(listingSaved);
    } else {
      yield* signing(
        "Change your island's network",
        (_, _) {},
        network: network,
      );
    }
  }
}
