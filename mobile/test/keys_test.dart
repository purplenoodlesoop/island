import "dart:convert";
import "dart:typed_data";

import "package:flutter_test/flutter_test.dart";
import "package:island/island/model/keys.dart";
import "package:island/lock/model/roster_check.dart";

void main() {
  final shared = Uint8List.fromList(List.generate(32, (at) => at));
  final plain = utf8.encode(
    "island sealed enrolment test, longer than one block of thirty-two bytes",
  );

  test("sealing matches the edge's", () {
    const request = "island/v1 enrol request";
    const reply = "island/v1 enrol reply";
    final nonce = List.generate(12, (at) => 0xa0 + at);
    final requested = base64Decode(
      "oKGio6SlpqeoqaqrhhOJpex7T+6sGTJST0njpGQEOSl5SBjLQLah+EuYyHFtGO1f"
      "qK4GelKttpyWRUduYotUEfNm+75sk4XKRQJjsiKVlq9rCYNE6dncw54RhWjqH8m16uUh",
    );
    final replied = base64Decode(
      "oKGio6Slpqeoqaqrx1/bjOfbVG9mm1h9uGOrvN1fW2w6Q0F1RNl46QqhhPhgd90ux9a3"
      "r9m+cJ8MusCg9lpPM90E4sES3YCzMSmZhfIOblO2i+ZtfeEaMhVLPUG3B0zX+KzC",
    );
    final empty = base64Decode("oKGio6SlpqeoqaqrSuEhEOy615u5CZ3KPA0vKQ==");
    expect(shared.sealed(request, plain, nonce: nonce), requested);
    expect(shared.sealed(reply, plain, nonce: nonce), replied);
    expect(shared.sealed(request, const [], nonce: nonce), empty);
    expect(shared.opened(request, requested), plain);
    expect(shared.opened(reply, replied), plain);
    expect(shared.opened(request, empty), isEmpty);
    expect(shared.opened(reply, requested), isNull);
    expect(
      shared.opened(
        request,
        requested.map((byte) => (byte + 1) & 0xff).toList(),
      ),
      isNull,
    );
    expect(shared.opened(request, requested.sublist(0, 27)), isNull);
    final sealed = shared.sealed(request, plain);
    expect(shared.opened(request, sealed), plain);
    expect(shared.sealed(request, plain), isNot(sealed));
  });

  test("an offer's proof matches the hub's", () {
    expect(
      "ICEiIyQlJicoKSorLC0uLzAxMjM0NTY3ODk6Ozw9Pj8="
          .pairMac(
            PairProof.offerBytes("from", "to", utf8.encode("kem"), 1795700000),
          )
          .map((byte) => byte.toRadixString(16).padLeft(2, "0"))
          .join(),
      "e2b693216970bb378344ba9c8fe9ad43574a4a2685a78e2b07d74f9637a43b64",
    );
    expect(
      "ICEiIyQlJicoKSorLC0uLzAxMjM0NTY3ODk6Ozw9Pj8="
          .pairMac(
            PairProof.answerBytes(
              "from",
              "to",
              utf8.encode("kem"),
              utf8.encode("ct"),
            ),
          )
          .map((byte) => byte.toRadixString(16).padLeft(2, "0"))
          .join(),
      "57e3f5a17aa33ad966650e0a1fe07350dd7e83e90f9da5b699cd43f435be0132",
    );
  });

  test("the identity proof key matches the hub's", () {
    final shared = base64Decode("Sl2dW6TOLeFyjjv0gDUPJeB+IclH0Z4zdvCbPB4WF0I=");
    const alice = "hSDwCYkwp1R0i33ctD73Wg2/Og0mOBr066SpjqqbTmo=";
    const bob = "3p7bfXt9wbTTW2HC7OQ1Nz+DQ8hbeGdNrfx+FG+IK08=";
    expect(
      shared.identityProofKey(alice, bob),
      "a7p2cLseeF2yG2B2aXXOC1RbPtHpmQJhS5xUYq1nyO4=",
    );
    expect(
      shared.identityProofKey(bob, alice),
      shared.identityProofKey(alice, bob),
    );
    expect(
      () => Uint8List(32).identityProofKey(alice, bob),
      throwsFormatException,
    );
  });

  test("names become the hub's labels", () {
    expect("My Laptop".label, "my-laptop");
    expect("--Phone 9a--".label, "phone-9a");
    expect("🏝".label, isNull);
    expect("Laptop".label, "laptop".label);
  });

  test("a call's tag matches the edge's", () {
    expect(
      "ICEiIyQlJicoKSorLC0uLzAxMjM0NTY3ODk6Ozw9Pj8=".callValue(
        "/island.v1.Island/Members",
        1795700000,
      ),
      "1795700000."
      "ff2549aae834b1959966cb3c6ac513bd9f1fc0eb563c4c549d24e6c733280805",
    );
  });

  test("a rejoin proof matches the edge's", () {
    expect(
      "ICEiIyQlJicoKSorLC0uLzAxMjM0NTY3ODk6Ozw9Pj8="
          .rejoinProof(
            "AAECAwQFBgcICQoLDA0ODxAREhMUFRYXGBkaGxwdHh8=",
            1795700000,
          )
          .map((byte) => byte.toRadixString(16).padLeft(2, "0"))
          .join(),
      "0699851c646fac375e62108e4818ca09c5cb653c122e47174a9ae446816fe165",
    );
  });
}
