import "package:fast_immutable_collections/fast_immutable_collections.dart";
import "package:fixnum/fixnum.dart";
import "package:flutter_test/flutter_test.dart";
import "package:island/follow/directory.dart";
import "package:island/gen/island/v1/island.pb.dart";
import "package:island/island/model/deployment.dart";
import "package:island/island/model/plan.dart";
import "package:island/join/model/invitation.dart";

void main() {
  const hubKey = "wRs65914Nvipn5KxpZYnwm7AI+kAjaWhUV55Ey5FQ1g=";
  const edgeKey = "mOiXeeJ2nnJGIUHiEs7BlKeFotl7WT7r/iOyvurMzW8=";
  const psk = "bYX56xPXN4RGNAWG9Y2MU5qsTUhEB5pEozDvEMDbPao=";
  const laptopKey = "NLEJ+0xTotzw2wlKEh1zJis856G4Vi4toOXgwiCkGlw=";
  const at = Deployment(
    host: "203.0.113.3",
    port: 7443,
    certificate: "",
    hubKey: hubKey,
    hubAddress: "10.20.0.1",
    edgeKey: edgeKey,
    edgeAddress: "10.20.0.3",
    edgePort: 51820,
    prefix: 24,
    coordinatorPort: 7400,
    edgeKem: "",
    hubSigning: HubSigning(ed25519: "", mlDsa: ""),
    poolFirst: "10.20.0.20",
    poolLast: "10.20.0.99",
  );
  final membership = Membership(
    address: "10.20.0.20",
    prefix: 24,
    dns: "10.20.0.1",
    hub: Endpoint(
      publicKey: "edge-says-this-is-the-hub=",
      presharedKey: psk,
      host: "198.51.100.1",
      port: 51820,
      allowedIps: ["0.0.0.0/0"],
    ),
    edge: Endpoint(
      publicKey: edgeKey,
      presharedKey: psk,
      host: "198.51.100.9",
      port: 51820,
      allowedIps: ["0.0.0.0/0"],
    ),
    coordinator: "10.20.0.3:7400",
  );
  final plan = membership.plan("private=", at)!;
  final laptop = Neighbour(
    name: "laptop",
    address: "10.20.0.21",
    publicKey: laptopKey,
    host: "198.51.100.7",
    port: 40000,
  );
  final roster = Roster(
    members: [
      Admitted(name: "laptop", publicKey: laptopKey, address: "10.20.0.21"),
    ],
  );

  test("keys, routes and the edge's endpoint come from the build", () {
    expect(plan.config, contains("PublicKey = $hubKey"));
    expect(plan.config, isNot(contains("edge-says-this-is-the-hub=")));
    expect(plan.config, contains("AllowedIPs = 10.20.0.0/24"));
    expect(plan.config, contains("AllowedIPs = 10.20.0.3/32"));
    expect(plan.config, isNot(contains("0.0.0.0/0")));
    expect(plan.config, contains("Endpoint = 203.0.113.3:51820"));
    expect(plan.config, isNot(contains("198.51.100.1")));
  });

  test("an enrolment outside the island's subnet is refused", () {
    expect(
      (membership.deepCopy()..address = "192.0.2.5").plan("p=", at),
      isNull,
    );
    expect(
      (membership.deepCopy()
            ..edge.presharedKey = "$psk\nAllowedIPs = 0.0.0.0/0")
          .plan("p=", at),
      isNull,
    );
  });

  Located seen(Map<String, String> endpoints, {String? hub}) => (
    endpoints: endpoints,
    hub: hub,
    candidates: null,
    starts: null,
    hubCandidates: null,
    hubListedAt: null,
    homeHeard: null,
    services: null,
    hubName: null,
    rosterVersion: Int64(2),
    rosterDigest: const <int>[],
    at: DateTime.now(),
  );

  test("home's endpoint comes only from home's signed directory", () {
    expect(plan.hub.endpoint, isNull);
    expect(
      plan.located(seen({}, hub: "198.51.100.2:51820")).config,
      contains("Endpoint = 198.51.100.2:51820"),
    );
  });

  test("DNS comes from the build, not the edge", () {
    expect(
      (membership.deepCopy()..dns = "10.20.0.3").plan("p=", at)!.config,
      contains("DNS = 10.20.0.1"),
    );
  });

  test("under lockdown only the roster's members are neighbours", () {
    const locked = Deployment(
      host: "203.0.113.3",
      port: 7443,
      certificate: "",
      hubKey: hubKey,
      hubAddress: "10.20.0.1",
      edgeKey: edgeKey,
      edgeAddress: "10.20.0.3",
      edgePort: 51820,
      prefix: 24,
      coordinatorPort: 7400,
      edgeKem: "",
      hubSigning: HubSigning(ed25519: "", mlDsa: ""),
      poolFirst: "10.20.0.20",
      poolLast: "10.20.0.99",
      lockKeys: IListConst([LockPin(name: "laptop", ed25519: "", mlDsa: "")]),
    );
    expect(laptop.fellow(roster, locked), isNotNull);
    expect(laptop.fellow(null, locked), isNull);
    expect(
      (laptop.deepCopy()..address = "10.20.0.22").fellow(roster, locked),
      isNull,
    );
    expect(
      (laptop.deepCopy()..host = "evil\nhost").fellow(roster, locked)?.endpoint,
      isNull,
    );
  });

  test("a neighbour has a peer only with a pair key and a fresh listing", () {
    final met = plan
        .met(IList([laptop.fellow(null, at)!]))
        .located(seen({laptopKey: "198.51.100.8:40000"}));
    expect(met.config, isNot(contains(laptopKey)));
    expect(met.rekeyedFellow(laptopKey, psk).config, contains(laptopKey));
    expect(
      plan
          .met(IList([laptop.fellow(null, at)!]), {laptopKey: psk})
          .located(seen({laptopKey: "198.51.100.8:40000"}))
          .config,
      contains(laptopKey),
    );
    final unlisted = met.rekeyedFellow(laptopKey, psk).located(seen({}));
    expect(unlisted.config, isNot(contains(laptopKey)));
    final stale = met
        .rekeyedFellow(laptopKey, psk)
        .routed(const {}, DateTime.now().add(const Duration(minutes: 6)));
    expect(stale.config, isNot(contains(laptopKey)));
  });

  test("a neighbour's endpoint comes only from home's directory", () {
    final met = plan
        .met(IList([laptop.fellow(null, at)!]))
        .rekeyedFellow(laptopKey, psk);
    expect(met.config, isNot(contains("198.51.100.7")));
    expect(
      met.located(seen({laptopKey: "198.51.100.8:40000"})).config,
      contains("Endpoint = 198.51.100.8:40000"),
    );
  });

  test("a neighbour carries its /32 only while its handshake is fresh", () {
    final met = plan
        .met(IList([laptop.fellow(null, at)!]))
        .rekeyedFellow(laptopKey, psk)
        .located(seen({laptopKey: "198.51.100.8:40000"}));
    final now = DateTime(2026, 11, 26, 12);
    expect(met.config, isNot(contains("10.20.0.21/32")));
    final fresh = met.routed({
      laptopKey: now
          .subtract(const Duration(seconds: 30))
          .millisecondsSinceEpoch,
    }, now);
    expect(fresh.config, contains("AllowedIPs = 10.20.0.21/32"));
    final stale = met.routed({
      laptopKey: now
          .subtract(const Duration(minutes: 5))
          .millisecondsSinceEpoch,
    }, now);
    expect(stale.direct, isEmpty);
    expect(fresh.met(const IListConst([])).direct, isEmpty);
  });

  test("a neighbour that does not answer goes through home until a new "
      "handshake", () {
    final now = DateTime(2026, 11, 26, 12);
    int moment(int seconds) =>
        now.add(Duration(seconds: seconds)).millisecondsSinceEpoch;
    final direct = plan
        .met(IList([laptop.fellow(null, at)!]))
        .rekeyedFellow(laptopKey, psk)
        .located(seen({laptopKey: "198.51.100.8:40000"}))
        .routed({laptopKey: moment(-40)}, now);
    expect(direct.direct, {laptopKey});
    expect(direct.unanswered("another", now).direct, {
      laptopKey,
    }, reason: "only the one that does not answer");
    expect(
      direct.unanswered("another", now, start: "again").direct,
      isEmpty,
      reason: "all give up the link of one that starts again",
    );
    final through = direct.unanswered(laptopKey, now, start: "again");
    expect(through.direct, isEmpty);
    expect(through.start, "again");
    // WireGuard goes on trying the same address.
    expect(through.config, contains("Endpoint = 198.51.100.8:40000"));
    expect(through.routed({laptopKey: moment(-40)}, now).direct, isEmpty);
    expect(through.routed({laptopKey: moment(1)}, now).direct, {laptopKey});
  });

  test("a pair's key survives the neighbour list being sent again", () {
    final met = plan
        .met(IList([laptop.fellow(null, at)!]))
        .rekeyedFellow(laptopKey, psk);
    expect(met.met(IList([laptop.fellow(null, at)!])).config, contains(psk));
  });

  test("IPv6 endpoints are bracketed", () {
    expect(Plan.endpointOf("2a0d::1", 51820), "[2a0d::1]:51820");
  });

  test("invitations come from a QR code or four digits", () {
    expect(
      Invitation.scanned(Invitation.payload("abc123")),
      const Invitation.code("abc123"),
    );
    expect(Invitation.scanned("https://example.org/enrol?code=x"), isNull);
    expect(Invitation.typed(" 0427 "), const Invitation.pin("0427"));
    expect(Invitation.typed("427"), isNull);
    expect(Invitation.typed("12a4"), isNull);
    final request = const Invitation.pin("0427")
        .request(name: "Phone", publicKey: "key=");
    expect((request.invitation as EnrolSecretsInvitationPin).pin, "0427");
    expect(request.invitation is EnrolSecretsInvitationCode, isFalse);
  });

  test("an apply says what changed, never a key", () {
    const other = "mPmfWm5e2q6sW3T+fK8rmRsl3Nmz6c4ZQ6DR3Uso0EE=";
    expect(plan.changesFrom(null), contains("home wRs65914"));
    expect(plan.changesFrom(plan), "nothing the tunnel sees changed");
    final rotated = plan.rekeyedEdge(other).rekeyedHub(other);
    final said = rotated.changesFrom(plan);
    expect(said, contains("the edge's key rotated"));
    expect(said, contains("home's key changed"));
    expect(said, isNot(contains(other.substring(0, 8))));
    expect(said, isNot(contains(psk.substring(0, 8))));
    expect(
      plan.located(seen({}, hub: "198.51.100.2:51820")).changesFrom(plan),
      "home's endpoint now 198.51.100.2:51820",
    );
  });
}
