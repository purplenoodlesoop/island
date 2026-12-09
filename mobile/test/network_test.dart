import "dart:convert";
import "dart:typed_data";

import "package:caffeine/caffeine.dart";
import "package:collection/collection.dart";
import "package:fast_immutable_collections/fast_immutable_collections.dart";
import "package:fixnum/fixnum.dart";
import "package:flutter_secure_storage/flutter_secure_storage.dart";
import "package:flutter_test/flutter_test.dart";
import "package:island/follow/follower.dart";
import "package:island/gen/island/v1/island.pb.dart";
import "package:island/island/edge.dart";
import "package:island/island/keeper.dart";
import "package:island/island/model/deployment.dart";
import "package:island/island/model/held.dart";
import "package:island/island/model/kept_hub.dart";
import "package:island/island/model/network.dart";
import "package:island/island/model/plan.dart";
import "package:island/join/model/invitation.dart";
import "package:island/join/model/joining.dart";
import "package:island/lock/model/roster_check.dart";
import "package:island/members/store/calls.dart";
import "package:island_tunnel/island_tunnel.dart";

final class _Signatures implements TunnelPlatform {
  @override
  Future<bool> lockVerify({
    required Uint8List ed25519Public,
    required Uint8List mlDsaPublic,
    required Uint8List message,
    required Uint8List ed25519Signature,
    required Uint8List mlDsaSignature,
  }) async => const ListEquality<int>().equals(ed25519Public, ed25519Signature);

  @override
  Future<String> publicKey(String private) async => private;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

SignedRoster _signed(Roster roster, List<LockKey> by, [List<int>? carried]) =>
    SignedRoster(
      roster: roster.writeToBuffer(),
      signer: by.first.fingerprint,
      ed25519Signature: by.first.ed25519,
      mlDsaSignature: by.first.mlDsa,
      countersignatures: [
        for (final key in by.skip(1))
          Countersignature(
            signer: key.fingerprint,
            ed25519Signature: key.ed25519,
            mlDsaSignature: key.mlDsa,
          ),
      ],
      network: carried,
    );

List<int> _sequence(int size, int Function(int) step) => [
  for (var at = 0; at < size; at++) step(at) % 256,
];

String _base64(int size, int Function(int) step) =>
    base64Encode(_sequence(size, step));

Map<String, Object?> _vector() {
  final body = _base64(100, (at) => at * 7);
  final lines = [
    for (var at = 0; at < body.length; at += 64)
      body.substring(at, at + 64 > body.length ? body.length : at + 64),
  ];
  return {
    "host": "203.0.113.10",
    "port": 7443,
    "certificate":
        "-----BEGIN CERTIFICATE-----\n${lines.join("\n")}\n"
        "-----END CERTIFICATE-----\n",
    "hubKey": "wRs65914Nvipn5KxpZYnwm7AI+kAjaWhUV55Ey5FQ1g=",
    "hubAddress": "10.20.0.1",
    "edgeKey": "mOiXeeJ2nnJGIUHiEs7BlKeFotl7WT7r/iOyvurMzW8=",
    "edgeAddress": "10.20.0.3",
    "edgeName": "edge",
    "edgePort": 51820,
    "prefix": 24,
    "coordinatorPort": 7400,
    "edgeKem": _base64(1184, (at) => at),
    "hubSigning": {
      "ed25519": _base64(32, (at) => at + 1),
      "mlDsa": _base64(1952, (at) => at * 3),
    },
    "poolFirst": "10.20.0.10",
    "poolLast": "10.20.0.200",
    "machines": [
      {
        "name": "server",
        "address": "10.20.0.2",
        "publicKey": "bYX56xPXN4RGNAWG9Y2MU5qsTUhEB5pEozDvEMDbPao=",
      },
    ],
    "lockKeys": [
      {
        "name": "phone",
        "ed25519": _base64(32, (at) => at * 5),
        "mlDsa": _base64(1952, (at) => at * 11),
      },
      {
        "name": "recovery",
        "ed25519": _base64(32, (at) => at * 13),
        "mlDsa": _base64(1952, (at) => at * 17),
        "recovery": true,
      },
    ],
    "minRosterVersion": 3,
    "rosterDigest": _sequence(
      32,
      (at) => at,
    ).map((byte) => byte.toRadixString(16).padLeft(2, "0")).join(),
  };
}

const _digest = "zltGngqLv2bPswvatkQA1-CG0VDTcz7yzrNKIAv2Mqs";
const _code = "00112233445566778899aabbccddeeff0011223344556677";
const _invite =
    "island:enrol?code=$_code&edge=203.0.113.10%3A7443&network=$_digest";

Deployment _deployment() => Deployment.fromJson(_vector());

void main() {
  test("the shared vector encodes to the bytes the coordinator serves", () {
    final at = _deployment();
    expect(at.encoded.length, 7568);
    expect(at.digest, _digest);
    expect(
      requestToken(_code)
          .map((byte) => byte.toRadixString(16).padLeft(2, "0"))
          .join(),
      "41cce86e7ddfda8770fcdc7553927b3172036b7b8a85fba9142873a8ae98e1b4",
    );
    expect(at.deliverPort, 740);
  });

  test("a stored descriptor decodes to the deployment it came from", () {
    final at = _deployment();
    expect(DeploymentNetwork.decoded(at.encoded), at);
    expect(DeploymentNetwork.decoded([...at.encoded, 0xb8, 0x01, 0x01]), null);
    expect(
      DeploymentNetwork.decoded([0x08, 0x02, ...at.encoded.skip(2)]),
      null,
    );
    expect(
      DeploymentNetwork.decoded(at.copyWith(edgeKem: "AAAA").encoded),
      null,
    );
  });

  test("any one change to the network moves its digest", () {
    final at = _deployment();
    final changed = <Deployment>[
      at.copyWith(host: "203.0.113.11"),
      at.copyWith(port: 7444),
      at.copyWith(certificate: ""),
      at.copyWith(hubKey: "bYX56xPXN4RGNAWG9Y2MU5qsTUhEB5pEozDvEMDbPao="),
      at.copyWith(hubAddress: "10.20.0.4"),
      at.copyWith(edgeKey: "bYX56xPXN4RGNAWG9Y2MU5qsTUhEB5pEozDvEMDbPao="),
      at.copyWith(edgeAddress: "10.20.0.5"),
      at.copyWith(edgeName: "rented"),
      at.copyWith(edgePort: 51821),
      at.copyWith(prefix: 16),
      at.copyWith(coordinatorPort: 7402),
      at.copyWith(edgeKem: _base64(1184, (at) => at + 1)),
      at.copyWith(
        hubSigning: at.hubSigning.copyWith(ed25519: _base64(32, (at) => at)),
      ),
      at.copyWith(
        hubSigning: at.hubSigning.copyWith(mlDsa: _base64(1952, (at) => at)),
      ),
      at.copyWith(poolFirst: "10.20.0.11"),
      at.copyWith(poolLast: "10.20.0.201"),
      at.copyWith(machines: const IListConst([])),
      at.copyWith(lockKeys: at.lockKeys.removeAt(1)),
      at.copyWith(minRosterVersion: 4),
      at.copyWith(deliverPort: 741),
      at.copyWith(rosterDigest: ""),
    ];
    final digests = {at.digest, for (final each in changed) each.digest};
    expect(digests.length, changed.length + 1);
  });

  test("an invitation reads the same from a QR code and as text", () {
    final at = _deployment();
    const expected = Invitation.code(
      _code,
      network: NetworkPointer(
        host: "203.0.113.10",
        port: 7443,
        digest: _digest,
      ),
    );
    expect(Invitation.payload(_code, at: at), _invite);
    expect(Invitation.scanned(_invite), expected);
    expect(Invitation.scanned("  $_invite\n"), expected);
    expect(
      Invitation.scanned(Invitation.payload(_code)),
      const Invitation.code(_code),
    );
    final v6 = at.copyWith(host: "2001:db8::1");
    expect(
      Invitation.scanned(Invitation.payload(_code, at: v6)),
      Invitation.code(
        _code,
        network: NetworkPointer(
          host: "2001:db8::1",
          port: 7443,
          digest: v6.digest,
        ),
      ),
    );
    expect(
      Invitation.scanned("island:enrol?code=$_code&edge=203.0.113.10"),
      null,
    );
    expect(
      Invitation.scanned(
        "island:enrol?code=$_code&edge=203.0.113.10%3A7443&network=short",
      ),
      null,
    );
    expect(Invitation.scanned("https://example.org/enrol?code=$_code"), null);
    expect(Invitation.scanned("0427"), null);
  });

  group("the stored network", () {
    setUp(() => Keeper.store = const DeviceStore());
    final at = _deployment();
    final json = jsonEncode(_vector());
    Future<String?> none() async => null;
    Future<String?> baked() async => json;

    test(
      "a build with a deployment seeds it and leaves membership alone",
      () async {
        final membership = base64Encode(
          Membership(address: "10.20.0.20").writeToBuffer(),
        );
        FlutterSecureStorage.setMockInitialValues({
          "island.private-key": "private",
          "island.membership": membership,
          "island.edge-base": "base",
        });
        expect(await Edge(baked: baked).deployment(), at);
        expect(await const Keeper().network(), at.encoded);
        final kept = await const Keeper().read();
        expect(kept, isA<HeldMember>());
        expect((kept as HeldMember).privateKey, "private");
        expect(kept.membership.address, "10.20.0.20");
      },
    );

    test("a later public build finds what the earlier one stored", () async {
      FlutterSecureStorage.setMockInitialValues({});
      await Edge(baked: baked).deployment();
      final public = Edge(baked: none);
      expect(await public.deployment(), at);
      expect((await public.target(const Invitation.pin("0427"))).at, at);
      final same = await public.target(
        const Invitation.code(
          _code,
          network: NetworkPointer(
            host: "203.0.113.10",
            port: 7443,
            digest: _digest,
          ),
        ),
      );
      expect(same.at, at);
      expect(same.fetched, null);
    });

    test("a public build that knows no island asks for an invite", () async {
      FlutterSecureStorage.setMockInitialValues({});
      final public = Edge(baked: none);
      expect(await public.deployment(), null);
      await expectLater(
        public.target(const Invitation.pin("0427")),
        throwsA(
          isA<JoinRefused>().having(
            (refusal) => refusal.problem,
            "problem",
            JoinRefused.unknown,
          ),
        ),
      );
      await expectLater(
        public.target(const Invitation.code("old")),
        throwsA(
          isA<JoinRefused>().having(
            (refusal) => refusal.problem,
            "problem",
            JoinRefused.older,
          ),
        ),
      );
    });

    test("a build with a deployment refuses another island's invite", () async {
      FlutterSecureStorage.setMockInitialValues({});
      await expectLater(
        Edge(baked: baked).target(
          const Invitation.code(
            _code,
            network: NetworkPointer(
              host: "198.51.100.7",
              port: 7443,
              digest: "AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA",
            ),
          ),
        ),
        throwsA(
          isA<JoinRefused>().having(
            (refusal) => refusal.problem,
            "problem",
            JoinRefused.another,
          ),
        ),
      );
    });

    test("a rebuilt deployment is offered for approval, never taken", () async {
      FlutterSecureStorage.setMockInitialValues({});
      await Edge(baked: baked).deployment();
      final moved = {..._vector(), "host": "203.0.113.20"};
      Future<String?> rebuilt() async => jsonEncode(moved);
      final again = Edge(baked: rebuilt);
      expect((await again.deployment())?.host, "203.0.113.10");
      final offered = await again.bakedOffer();
      expect(offered?.host, "203.0.113.20");
      expect(
        offered?.previous,
        at.encoded.networkDigest
            .map((byte) => byte.toRadixString(16).padLeft(2, "0"))
            .join(),
      );
      expect(at.changesTo(offered!), [
        "Moves the edge's enrolment to 203.0.113.20:7443",
      ]);
      expect(await Edge(baked: baked).bakedOffer(), null);
    });
  });

  group("a new version of the network", () {
    final keys = [
      LockPin(
        name: "phone",
        ed25519: _base64(32, (at) => at * 5),
        mlDsa: _base64(1952, (at) => at * 11),
      ),
      LockPin(
        name: "laptop",
        ed25519: _base64(32, (at) => at * 7),
        mlDsa: _base64(1952, (at) => at * 19),
      ),
    ];
    final start = _deployment().copyWith(
      lockKeys: keys.lock,
      minRosterVersion: 0,
      rosterDigest: "",
    );
    final phone = start.genesis.first;
    final laptop = start.genesis.last;
    const nas = MachinePin(
      name: "nas",
      address: "10.20.0.5",
      publicKey: "CwiFBZYYBrpEkbg+y57uF2+NAnEz9j2qPQRpnNs4+7k=",
    );
    final next = start
        .copyWith(machines: [...start.machines, nas].lock)
        .following(start);
    final first = Roster(version: Int64(1), lockKeys: start.genesis);
    final held = _signed(first, [phone]);
    Roster changed(Deployment to) => Roster(
      version: Int64(2),
      lockKeys: start.genesis,
      previous: SignedRosterCheck.digest(held.roster),
      network: to.encoded.networkDigest,
    );
    const tunnel = IslandTunnel();
    setUp(() => IslandTunnel.platform = _Signatures());

    test("reads in plain words and names the one it replaces", () {
      expect(start.changesTo(next), ["Adds machine nas · 10.20.0.5"]);
      expect(DeploymentNetwork.decoded(next.encoded), next);
      expect(next.sameContent(next.content), isTrue);
      expect(next.content.encoded, isNot(next.encoded));
    });

    test("takes two trusted devices, signed over a linked version", () async {
      Future<Roster?> verified(SignedRoster signed) =>
          signed.verified(current: held, deployment: start, tunnel: tunnel);
      expect(
        await held.verified(current: null, deployment: start, tunnel: tunnel),
        isNotNull,
      );
      expect(
        await verified(_signed(changed(next), [phone], next.encoded)),
        null,
      );
      expect(
        await verified(_signed(changed(next), [phone, phone], next.encoded)),
        null,
      );
      expect(
        (await verified(_signed(changed(next), [phone, laptop], next.encoded)))
            ?.network,
        next.encoded.networkDigest,
      );
      final proposed = await _signed(
        changed(next),
        [phone],
        next.encoded,
      ).proposed(current: held, deployment: start, tunnel: tunnel);
      expect(proposed?.network, next);
    });

    test("refuses versions the edge forged or carried wrong", () async {
      Future<Roster?> verified(SignedRoster signed) =>
          signed.verified(current: held, deployment: start, tunnel: tunnel);
      final forged = start
          .copyWith(hubKey: "NLEJ+0xTotzw2wlKEh1zJis856G4Vi4toOXgwiCkGlw=")
          .following(start);
      expect(await verified(_signed(changed(next), [phone, laptop])), null);
      expect(
        await verified(_signed(changed(next), [phone, laptop], forged.encoded)),
        null,
      );
      final unlinked = next.copyWith(previous: "");
      expect(
        await verified(
          _signed(changed(unlinked), [phone, laptop], unlinked.encoded),
        ),
        null,
      );
      final stranger = LockKey(
        ed25519: _sequence(32, (at) => at * 23),
        mlDsa: _sequence(1952, (at) => at * 29),
      );
      expect(
        await verified(
          _signed(changed(next), [stranger, laptop], next.encoded),
        ),
        null,
      );
      final approved = _signed(changed(next), [phone, laptop], next.encoded);
      final later = start.copyWith(edgeName: "relay").following(start);
      final skipped = Roster(
        version: Int64(3),
        lockKeys: start.genesis,
        previous: SignedRosterCheck.digest(approved.roster),
        network: later.encoded.networkDigest,
      );
      expect(
        await _signed(
          skipped,
          [phone, laptop],
          later.encoded,
        ).verified(current: approved, deployment: next, tunnel: tunnel),
        null,
      );
      final onward = later.copyWith(previous: "").following(next);
      expect(
        await _signed(
          Roster(
            version: Int64(3),
            lockKeys: start.genesis,
            previous: SignedRosterCheck.digest(approved.roster),
            network: onward.encoded.networkDigest,
          ),
          [phone, laptop],
          onward.encoded,
        ).verified(current: approved, deployment: next, tunnel: tunnel),
        isNotNull,
      );
    });

    test("a waiting proposal hides the offer that names its version", () {
      final waiting = _signed(changed(next), [phone], next.encoded);
      final other = start.copyWith(edgeName: "relay").following(start);
      expect(waiting.hides(next.content, first), isTrue);
      expect(waiting.hides(next, null), isTrue);
      expect(waiting.hides(other, first), isFalse);
      expect(
        _signed(changed(next)..version = Int64(3), [
          phone,
        ], next.encoded).hides(next, first),
        isFalse,
      );
      expect(waiting.hides(next, changed(next)), isFalse);
      expect(_signed(changed(next), [phone]).hides(next, first), isFalse);
      expect(
        _signed(changed(next), [phone], other.encoded).hides(next, first),
        isFalse,
      );
    });

    test(
      "Trust on an offer a proposal already names confirms that proposal",
      () {
        final waiting = _signed(changed(next), [phone], next.encoded);
        expect(
          waiting.trusting(next, held: first, mine: laptop),
          NetworkTrust.countersign,
        );
        final other = start.copyWith(edgeName: "relay").following(start);
        expect(
          waiting.trusting(other, held: first, mine: laptop),
          NetworkTrust.signNew,
        );
      },
    );

    test("Trust on an offer this device already proposed signs nothing", () {
      expect(
        _signed(changed(next), [
          phone,
        ], next.encoded).trusting(next, held: first, mine: phone),
        NetworkTrust.alreadySigned,
      );
    });
  });

  group("a fresh device whose pins predate a change to the lock keys", () {
    final keys = [
      LockPin(
        name: "phone",
        ed25519: _base64(32, (at) => at * 5),
        mlDsa: _base64(1952, (at) => at * 11),
      ),
      LockPin(
        name: "laptop",
        ed25519: _base64(32, (at) => at * 7),
        mlDsa: _base64(1952, (at) => at * 19),
      ),
    ];
    final bare = _deployment().copyWith(lockKeys: keys.lock);
    final phone = bare.genesis.first;
    final laptop = bare.genesis.last;
    final recovery = LockKey(
      name: "recovery",
      ed25519: _sequence(32, (at) => at * 13),
      mlDsa: _sequence(1952, (at) => at * 17),
      recovery: true,
    );
    final owner = Admitted(
      name: "phone",
      publicKey: "CwiFBZYYBrpEkbg+y57uF2+NAnEz9j2qPQRpnNs4+7k=",
      address: "10.20.0.11",
    );
    final own = _base64(32, (at) => at * 31 + 1);
    final first = _signed(
      Roster(version: Int64(2), lockKeys: bare.genesis, members: [owner]),
      [phone],
    );
    final start = bare.copyWith(
      minRosterVersion: 2,
      rosterDigest: SignedRosterCheck.digest(first.roster).hex,
    );
    final recovering = _signed(
      Roster(
        version: Int64(3),
        lockKeys: [...bare.genesis, recovery],
        members: [owner],
        previous: SignedRosterCheck.digest(first.roster),
      ),
      [phone, laptop],
    );
    final admitting = _signed(
      Roster(
        version: Int64(4),
        lockKeys: [...bare.genesis, recovery],
        members: [
          owner,
          Admitted(name: "guest", publicKey: own, address: "10.20.0.30"),
        ],
        previous: SignedRosterCheck.digest(recovering.roster),
      ),
      [phone],
    );
    const tunnel = IslandTunnel();
    setUp(() {
      IslandTunnel.platform = _Signatures();
      Keeper.store = const DeviceStore();
      FlutterSecureStorage.setMockInitialValues({});
    });

    test("refuses the roster that admits it when heard alone", () async {
      expect(
        await admitting.verified(
          current: null,
          deployment: start,
          tunnel: tunnel,
        ),
        null,
      );
    });

    test("is approved once it walks the edge's chain from its pins", () async {
      FlutterSecureStorage.setMockInitialValues({
        "island.private-key": own,
        "island.membership": base64Encode(
          Membership(address: "10.20.0.30").writeToBuffer(),
        ),
        "island.edge-base": "base",
      });
      await const Keeper().keepNetwork(start.encoded);
      final scope = Scope();
      addTearDown(scope.dispose);
      scope
        ..read(ownKey)
        ..read(trusted);
      followStarted(scope);
      while (scope.read(deployment) == null || scope.read(ownKey) == null) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
      expect(scope.read(approved), isFalse);
      final settled = scope.stream(approved).firstWhere((yes) => yes);
      for (final signed in [admitting, first, recovering, admitting]) {
        rosterHeard(scope, signed);
      }
      await settled.timeout(const Duration(seconds: 10));
      expect(scope.read(trusted)?.roster.version, Int64(4));
      expect((await const Keeper().roster())?.roster, admitting.roster);
    });

    Future<SignedRoster> walked(
      List<SignedRoster> history, {
      SignedRoster? from,
      SignedRoster? to,
    }) => IslandCalls.walked(
      from: from,
      to: to ?? history.last,
      history: (after) async => [
        for (final signed in history)
          if (Roster.fromBuffer(signed.roster).version > after) signed,
      ],
      verifies: (signed, current) async =>
          await signed.verified(
            current: current,
            deployment: start,
            tunnel: tunnel,
          ) !=
          null,
    );

    test("a member call walks home's history from what it trusts", () async {
      expect(
        (await walked([first, recovering, admitting])).roster,
        admitting.roster,
      );
      expect(
        (await walked([first, recovering, admitting], from: recovering)).roster,
        admitting.roster,
      );
      expect(await walked([first], from: first), first);
    });

    test("a member call refuses a link it cannot verify", () async {
      final forged = _signed(
        Roster.fromBuffer(recovering.roster)..lockKeys.removeLast(),
        [phone],
      );
      final skipped = _signed(
        Roster.fromBuffer(admitting.roster)..version = Int64(5),
        [phone],
      );
      await expectLater(
        walked([first, forged, admitting]),
        throwsA(isA<FormatException>()),
      );
      await expectLater(
        walked([first, recovering, skipped]),
        throwsA(isA<FormatException>()),
      );
    });

    test("a member call never goes back to an older roster", () async {
      await expectLater(
        walked([first, recovering], from: admitting, to: recovering),
        throwsA(isA<FormatException>()),
      );
    });
  });

  group("home's kept candidates", () {
    setUp(() {
      Keeper.store = const DeviceStore();
      FlutterSecureStorage.setMockInitialValues({});
    });
    final listedAt = DateTime.utc(2026, 12, 6, 9, 30);
    final kept = KeptHub(
      listedAt: listedAt,
      candidates: const IListConst(["192.168.1.2:51820", "[fd00::2]:51820"]),
    );

    test("are read back after a restart", () async {
      await const Keeper().keepHubCandidates(kept);
      final read = await const Keeper().hubCandidates();
      expect(read, kept);
      final local = DateTime(2026, 12, 6, 10, 30);
      await const Keeper().keepHubCandidates(kept.copyWith(listedAt: local));
      final zoned = (await const Keeper().hubCandidates())!.listedAt;
      expect(zoned.isUtc, isTrue);
      expect(zoned.isAtSameMomentAs(local), isTrue);
      const wifi = IListConst(["192.168.1.40 wlan0#1"]);
      final up = listedAt.add(const Duration(days: 2));
      final afresh = const Plan(
        privateKey: "private=",
        address: "10.20.0.22",
        prefix: 24,
        dns: "10.20.0.1",
        hub: Side(
          publicKey: "hub=",
          presharedKey: "",
          allowedIps: IListConst(["10.20.0.0/24"]),
          endpoint: "203.0.113.1:51820",
        ),
        edge: Side(
          publicKey: "edge=",
          presharedKey: "",
          allowedIps: IListConst(["10.20.0.3/32"]),
        ),
      ).cameUp(up).remembered(read).sited(wifi, up);
      expect(afresh.hubReach, "203.0.113.1:51820");
      expect(
        afresh.routed(const {}, up.add(const Duration(seconds: 180))).hubReach,
        "192.168.1.2:51820",
      );
    });

    test("a directory listing none clears them", () async {
      await const Keeper().keepHubCandidates(kept);
      await const Keeper().keepHubCandidates(
        KeptHub(listedAt: listedAt.add(const Duration(minutes: 1))),
      );
      expect(await const Keeper().hubCandidates(), isNull);
    });

    test("leaving the island deletes them", () async {
      await const Keeper().keepHubCandidates(kept);
      await const Keeper().forget();
      expect(await const Keeper().hubCandidates(), isNull);
    });
  });
}
