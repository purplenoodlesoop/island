import "package:fast_immutable_collections/fast_immutable_collections.dart";
import "package:flutter_test/flutter_test.dart";
import "package:island/island/model/facts.dart";
import "package:island/island/model/plan.dart";
import "package:island/island/model/status.dart";

void main() {
  const hub = "wRs65914Nvipn5KxpZYnwm7AI+kAjaWhUV55Ey5FQ1g=";
  const edge = "mOiXeeJ2nnJGIUHiEs7BlKeFotl7WT7r/iOyvurMzW8=";
  const psk = "bYX56xPXN4RGNAWG9Y2MU5qsTUhEB5pEozDvEMDbPao=";
  const laptop = "NLEJ+0xTotzw2wlKEh1zJis856G4Vi4toOXgwiCkGlw=";
  final start = DateTime(2030);
  DateTime at(int seconds) => start.add(Duration(seconds: seconds));
  int heard(int seconds) => at(seconds).millisecondsSinceEpoch;

  final plan =
      Plan(
            privateKey: "private=",
            address: "10.20.0.20",
            prefix: 24,
            dns: "10.20.0.1",
            hub: Side(
              publicKey: hub,
              presharedKey: psk,
              allowedIps: IList(const ["10.20.0.0/24"]),
              endpoint: "203.0.113.1:51820",
            ),
            edge: Side(
              publicKey: edge,
              presharedKey: psk,
              allowedIps: IList(const ["10.20.0.3/32"]),
              endpoint: "203.0.113.3:51820",
            ),
            neighbours: IList(const [
              Fellow(
                name: "laptop",
                address: "10.20.0.21",
                publicKey: laptop,
                presharedKey: psk,
                endpoint: "198.51.100.7:40000",
              ),
            ]),
            listed: const {laptop}.lock,
            locatedAt: start,
            locals: IList(const ["192.168.7.21 wifi"]),
          )
          .cameUp(start)
          .routed({hub: heard(0)}, at(1))
          .opened(const {laptop: 7500}.lock, at(2));

  Plan silent() => plan.routed({hub: heard(0)}, at(180));
  Plan linked() =>
      silent().routed({hub: heard(0), laptop: heard(181)}, at(182));

  test("while home answers, the edge's doors mean nothing", () {
    expect(plan.config, isNot(contains(":7500")));
    expect(
      plan.routed({hub: heard(0)}, at(179)).config,
      isNot(contains(":7500")),
    );
  });

  test("a neighbour is looked for behind the edge once home is silent", () {
    expect(plan.ladderDue(at(2)), at(11));
    expect(silent().config, contains("Endpoint = 203.0.113.3:7500"));
    expect(silent().direct, isEmpty);
    expect(linked().direct, {laptop});
    expect(linked().config, contains("AllowedIPs = 10.20.0.21/32"));
  });

  test("the pair's own key goes with it, and no other peer changes", () {
    final peer = linked().config.split("[Peer]").last;
    expect(peer, contains("PublicKey = $laptop"));
    expect(peer, contains("PresharedKey = $psk"));
    expect(linked().config, contains("Endpoint = 203.0.113.3:51820"));
    expect(linked().config, contains("Endpoint = 203.0.113.1:51820"));
  });

  test("the link outlives the last directory that home signed", () {
    final late = linked().routed({hub: heard(0), laptop: heard(590)}, at(600));
    expect(late.listedFresh, isFalse);
    expect(late.config, contains("Endpoint = 203.0.113.3:7500"));
    expect(late.direct, {laptop});
  });

  test("everything goes through home again at its first handshake", () {
    final back = linked().routed({
      hub: heard(200),
      laptop: heard(181),
    }, at(201));
    expect(back.standby, isFalse);
    expect(back.direct, isEmpty);
    expect(back.config, isNot(contains(":7500")));
  });

  test(
    "a link that never led through the edge stays when home falls silent",
    () {
      final direct = plan
          .routed({hub: heard(0), laptop: heard(5)}, at(6))
          .routed({hub: heard(0), laptop: heard(170)}, at(181));
      expect(direct.standby, isTrue);
      expect(direct.direct, {laptop});
      expect(direct.config, contains("Endpoint = 198.51.100.7:40000"));
    },
  );

  test("a home whose peer was only set again is not silent", () {
    final again = plan.routed({hub: heard(120)}, at(121)).routed({
      hub: 0,
    }, at(200));
    expect(again.standby, isFalse);
  });

  test("a door that closed or is no port leads nowhere", () {
    final closed = linked().opened(const IMapConst({}), at(190));
    expect(closed.config, isNot(contains(":7500")));
    expect(closed.direct, isEmpty);
    final elsewhere = linked().opened(const {laptop: 7502}.lock, at(190));
    expect(elsewhere.config, contains("Endpoint = 203.0.113.3:7502"));
    expect(
      plan.opened(const {laptop: 70000}.lock, at(3)).routed({
        hub: heard(0),
      }, at(180)).config,
      isNot(contains(":70000")),
    );
  });

  test("the list says so in plain words", () {
    final message = linked().message();
    final fellow = (Status.fromMessage(message) as StatusRunning).fellows.first;
    expect(fellow.throughEdge, isTrue);
    expect(fellow.facts().first, "Through the edge, sealed");
  });
}
