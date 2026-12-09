import "dart:convert";
import "dart:typed_data";

import "package:collection/collection.dart";
import "package:crypto/crypto.dart";
import "package:fast_immutable_collections/fast_immutable_collections.dart";
import "package:fixnum/fixnum.dart";
import "package:island/gen/island/v1/island.pb.dart";
import "package:island/island/model/deployment.dart";
import "package:island/island/model/network.dart";
import "package:island_tunnel/island_tunnel.dart";

extension LockKeyFingerprint on LockKey {
  Uint8List get fingerprint =>
      Uint8List.fromList(sha256.convert([...ed25519, ...mlDsa]).bytes);

  String get shown => fingerprint.shown;

  String get hexFingerprint => fingerprint.hex;

  String get named => recovery
      ? "your recovery phrase"
      : name.isEmpty
      ? "a device"
      : name;
}

extension FingerprintText on List<int> {
  String get hex =>
      map((byte) => byte.toRadixString(16).padLeft(2, "0")).join();

  String get shown {
    final hex = take(12)
        .map((byte) => byte.toRadixString(16).padLeft(2, "0"))
        .join()
        .toUpperCase();
    return [
      for (var at = 0; at < hex.length; at += 4) hex.substring(at, at + 4),
    ].join("-");
  }
}

extension WireGuardKeyFingerprint on String {
  String get keyFingerprint => sha256.convert(base64Decode(this)).bytes.shown;

  bool get wireGuardKey {
    if (contains(RegExp(r"[\s,]"))) {
      return false;
    }
    try {
      final bytes = base64Decode(this);
      return bytes.length == 32 && base64Encode(bytes) == this;
    } on FormatException {
      return false;
    }
  }
}

extension DeploymentPins on Deployment {
  IList<LockKey> get genesis => lockKeys
      .map(
        (pin) => LockKey(
          name: pin.name,
          ed25519: base64Decode(pin.ed25519),
          mlDsa: base64Decode(pin.mlDsa),
          recovery: pin.recovery,
        ),
      )
      .toIList();

  bool inSubnet(String address) {
    final octets = address.split(".");
    final hub = hubAddress.split(".");
    if (octets.length != 4 || prefix != 24) {
      return false;
    }
    final numbers = octets.map(int.tryParse).toList();
    return numbers.every((part) => part != null && part >= 0 && part <= 255) &&
        octets.take(3).join(".") == hub.take(3).join(".") &&
        [for (var at = 0; at < 4; at++) "${numbers[at]}" == octets[at]]
            .every((same) => same);
  }

  bool inPool(String address) {
    final last = int.tryParse(address.split(".").last);
    final first = int.tryParse(poolFirst.split(".").last);
    final final_ = int.tryParse(poolLast.split(".").last);
    return last != null &&
        first != null &&
        final_ != null &&
        last >= first &&
        last <= final_;
  }

  bool admissible(Admitted member) =>
      member.publicKey.wireGuardKey &&
      member.publicKey != hubKey &&
      member.publicKey != edgeKey &&
      machines.every(
        (machine) =>
            machine.publicKey != member.publicKey &&
            machine.address != member.address,
      ) &&
      inSubnet(member.address) &&
      inPool(member.address) &&
      member.address != hubAddress &&
      member.address != edgeAddress &&
      member.name.trim().isNotEmpty &&
      member.name.length <= 64 &&
      !member.name.contains(RegExp(r"[\r\n]"));
}

extension SignedRosterCheck on SignedRoster {
  static final _domain = utf8.encode("island/v1 roster");

  static Uint8List signedBytes(List<int> roster) =>
      Uint8List.fromList([..._domain, 0, ...roster]);

  static List<int> digest(List<int> roster) => sha256.convert(roster).bytes;

  Future<Roster?> verified({
    required SignedRoster? current,
    required Deployment deployment,
    required IslandTunnel tunnel,
  }) async {
    final checked = await _checked(current, deployment, tunnel);
    if (checked == null) {
      return null;
    }
    final trusted = _trusted(current, deployment);
    final enough =
        (!lockKeysChange(trusted, checked.roster.lockKeys) &&
            checked.network == null) ||
        checked.valid.length >= 2 ||
        checked.valid.any((key) => key.recovery);
    return enough ? checked.roster : null;
  }

  Future<
    ({Roster roster, LockKey by, IList<LockKey> valid, Deployment? network})?
  >
  proposed({
    required SignedRoster? current,
    required Deployment deployment,
    required IslandTunnel tunnel,
  }) async {
    final checked = await _checked(current, deployment, tunnel);
    return checked == null
        ? null
        : (
            roster: checked.roster,
            by: checked.valid.first,
            valid: checked.valid.toIList(),
            network: checked.network,
          );
  }

  static IList<LockKey> _trusted(SignedRoster? current, Deployment at) {
    if (current == null) {
      return at.genesis;
    }
    try {
      return Roster.fromBuffer(current.roster).lockKeys.toIList();
    } on Object {
      return at.genesis;
    }
  }

  Future<({Roster roster, List<LockKey> valid, Deployment? network})?> _checked(
    SignedRoster? current,
    Deployment deployment,
    IslandTunnel tunnel,
  ) async {
    final Roster candidate;
    final Roster? held;
    try {
      candidate = Roster.fromBuffer(roster);
      held = current == null ? null : Roster.fromBuffer(current.roster);
    } on Object {
      return null;
    }
    final before = held?.network ?? const <int>[];
    final moves = !const ListEquality<int>().equals(candidate.network, before);
    final next = moves && candidate.network.isNotEmpty
        ? DeploymentNetwork.decoded(network)
        : null;
    if (moves &&
        (next == null ||
            next.previous.isEmpty ||
            !const ListEquality<int>().equals(
              network.networkDigest,
              candidate.network,
            ))) {
      return null;
    }
    final trusted = _trusted(current, deployment);
    LockKey? trustedFor(List<int> fingerprint) => trusted.firstWhereOrNull(
      (key) => const ListEquality<int>().equals(key.fingerprint, fingerprint),
    );
    if (countersignatures.length >= trusted.length ||
        (held == null
            ? candidate.version.unsigned < BigInt.one
            : candidate.version.unsigned !=
                  held.version.unsigned + BigInt.one) ||
        candidate.version.unsigned < BigInt.from(deployment.minRosterVersion) ||
        !candidate.wellFormed(next ?? deployment)) {
      return null;
    }
    Future<LockKey?> check(
      List<int> fingerprint,
      List<int> ed,
      List<int> ml,
    ) async {
      final key = trustedFor(fingerprint);
      return key != null &&
              await tunnel.lockVerify(
                ed25519Public: Uint8List.fromList(key.ed25519),
                mlDsaPublic: Uint8List.fromList(key.mlDsa),
                message: signedBytes(roster),
                ed25519Signature: Uint8List.fromList(ed),
                mlDsaSignature: Uint8List.fromList(ml),
              )
          ? key
          : null;
    }

    final first = await check(signer, ed25519Signature, mlDsaSignature);
    if (first == null) {
      return null;
    }
    final valid = <String, LockKey>{first.fingerprint.hex: first};
    for (final extra in countersignatures) {
      final key = await check(
        extra.signer,
        extra.ed25519Signature,
        extra.mlDsaSignature,
      );
      if (key != null) {
        valid[key.fingerprint.hex] = key;
      }
    }
    final pinned =
        current != null ||
        deployment.rosterDigest.isEmpty ||
        digest(roster).hex == deployment.rosterDigest.toLowerCase();
    if (!pinned) {
      return null;
    }
    final recovered = valid.values.any((key) => key.recovery);
    final chained =
        current == null ||
        const ListEquality<int>().equals(
          candidate.previous,
          digest(current.roster),
        ) ||
        recovered;
    final linked =
        next == null ||
        before.isEmpty ||
        next.previous == before.hex ||
        recovered;
    return chained && linked
        ? (roster: candidate, valid: valid.values.toList(), network: next)
        : null;
  }

  static bool lockKeysChange(
    Iterable<LockKey> before,
    Iterable<LockKey> after,
  ) {
    Set<String> described(Iterable<LockKey> keys) =>
        keys.map((key) => "${key.fingerprint.hex}/${key.recovery}").toSet();
    final was = described(before);
    final now = described(after);
    return was.length != now.length || !was.containsAll(now);
  }
}

extension UnsignedVersion on Int64 {
  BigInt get unsigned => BigInt.parse(toStringUnsigned());
}

extension MemberLabel on String {
  String? get label {
    if (codeUnits.any((unit) => unit < 0x20 || unit > 0x7e)) {
      return null;
    }
    final mapped = toLowerCase().replaceAll(RegExp("[^a-z0-9]"), "-");
    final collapsed = mapped
        .split("-")
        .where((part) => part.isNotEmpty)
        .join("-");
    final slug = collapsed.length > 63 ? collapsed.substring(0, 63) : collapsed;
    return slug.isEmpty ? null : slug;
  }
}

extension RosterRules on Roster {
  bool wellFormed(Deployment deployment) {
    final labels = members.map((member) => member.name.label).toList();
    return lockKeys.any((key) => !key.recovery) &&
        lockKeys.every(
          (key) => key.ed25519.length == 32 && key.mlDsa.length == 1952,
        ) &&
        members.every(deployment.admissible) &&
        labels.every((label) => label != null) &&
        labels.toSet().length == labels.length &&
        members.map((member) => member.publicKey).toSet().length ==
            members.length &&
        members.map((member) => member.address).toSet().length ==
            members.length;
  }

  Admitted? admitting(String publicKey) =>
      members.firstWhereOrNull((member) => member.publicKey == publicKey);

  void rename(String publicKey, String name) {
    final member = admitting(publicKey);
    if (member == null) {
      return;
    }
    final was = member.name.label;
    for (final key in lockKeys.where(
      (key) => !key.recovery && key.name.label == was,
    )) {
      key.name = name;
    }
    member.name = name;
  }
}

enum NetworkTrust { signNew, countersign, alreadySigned }

extension WaitingProposal on SignedRoster {
  Deployment? waitingNetwork(Roster? held) {
    final Roster candidate;
    try {
      candidate = Roster.fromBuffer(roster);
    } on Object {
      return null;
    }
    final before = held?.network ?? const <int>[];
    final nextVersion = held == null
        ? candidate.version.unsigned >= BigInt.one
        : candidate.version.unsigned == held.version.unsigned + BigInt.one;
    final carried = DeploymentNetwork.decoded(network);
    return nextVersion &&
            carried != null &&
            candidate.network.isNotEmpty &&
            !const ListEquality<int>().equals(candidate.network, before) &&
            const ListEquality<int>().equals(
              network.networkDigest,
              candidate.network,
            )
        ? carried
        : null;
  }

  bool hides(Deployment offered, Roster? held) =>
      waitingNetwork(held)?.sameContent(offered) ?? false;

  bool signedBy(LockKey key) => [
    signer,
    ...countersignatures.map((each) => each.signer),
  ].any((each) => const ListEquality<int>().equals(each, key.fingerprint));

  NetworkTrust trusting(
    Deployment offered, {
    required Roster? held,
    required LockKey mine,
  }) => !hides(offered, held)
      ? NetworkTrust.signNew
      : signedBy(mine)
      ? NetworkTrust.alreadySigned
      : NetworkTrust.countersign;
}
