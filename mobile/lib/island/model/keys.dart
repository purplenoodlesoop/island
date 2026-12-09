import "dart:convert";
import "dart:math";
import "dart:typed_data";

import "package:crypto/crypto.dart";
import "package:cryptography/cryptography.dart"
    show SecretBox, SecretBoxAuthenticationError, SecretKeyData;
import "package:cryptography/dart.dart";

extension SharedSecret on Uint8List {
  String get enrolledEdge => _derive(const [], "island/v1 enrol edge");

  String pairedFor(String one, String other) {
    final first = one.compareTo(other) < 0 ? one : other;
    final second = first == one ? other : one;
    return _derive(const [], "island/v1 pair $first $second");
  }

  String rotatedFrom(String base) =>
      _derive(base64Decode(base), "island/v1 rotate edge");

  String identityProofKey(String own, String peer) {
    if (every((byte) => byte == 0)) {
      throw const FormatException("not a pair of WireGuard keys");
    }
    final ours = base64Decode(own);
    final theirs = base64Decode(peer);
    final ordered = _before(ours, theirs) ? [ours, theirs] : [theirs, ours];
    return base64Encode(
      _expandBytes(utf8.encode("island/v1 pair proof"), [
        ...ordered.first,
        ...ordered.last,
      ]),
    );
  }

  static bool _before(List<int> left, List<int> right) {
    for (var at = 0; at < left.length && at < right.length; at++) {
      if (left[at] != right[at]) {
        return left[at] < right[at];
      }
    }
    return left.length < right.length;
  }

  // ChaCha20-Poly1305 under a key of its own per label, a random nonce first.
  Uint8List sealed(String label, List<int> plain, {List<int>? nonce}) => _aead
      .encryptSync(plain, secretKey: _sealKey(label), nonce: nonce)
      .concatenation();

  Uint8List? opened(String label, List<int> sealed) {
    if (sealed.length < 28) {
      return null;
    }
    try {
      return Uint8List.fromList(
        _aead.decryptSync(
          SecretBox.fromConcatenation(sealed, nonceLength: 12, macLength: 16),
          secretKey: _sealKey(label),
        ),
      );
    } on SecretBoxAuthenticationError {
      return null;
    }
  }

  static const _aead = DartChacha20.poly1305Aead();

  SecretKeyData _sealKey(String label) =>
      SecretKeyData(_expand(const [], label));

  List<int> _expand(List<int> salt, String info) =>
      _expandBytes(salt, utf8.encode(info));

  List<int> _expandBytes(List<int> salt, List<int> info) {
    final key = Hmac(sha256, salt).convert(this).bytes;
    return Hmac(sha256, key).convert([...info, 1]).bytes;
  }

  String _derive(List<int> salt, String info) =>
      base64Encode(_expand(salt, info));
}

extension PairProof on String {
  static List<int> offerBytes(
    String from,
    String to,
    List<int> kemPublic,
    int issued,
  ) => _pairBytes("island/v1 pair offer", [
    utf8.encode(from),
    utf8.encode(to),
    kemPublic,
    utf8.encode("$issued"),
  ]);

  static List<int> answerBytes(
    String from,
    String to,
    List<int> kemPublic,
    List<int> ciphertext,
  ) => _pairBytes("island/v1 pair answer", [
    utf8.encode(from),
    utf8.encode(to),
    kemPublic,
    ciphertext,
  ]);

  static List<int> _pairBytes(String label, List<List<int>> parts) => [
    ...utf8.encode(label),
    for (final part in parts) ...[0, ...part],
  ];

  List<int> pairMac(List<int> bytes) {
    try {
      final key = base64Decode(this);
      return key.length == 32
          ? Hmac(sha256, key).convert(bytes).bytes
          : const [];
    } on FormatException {
      return const [];
    }
  }
}

extension CallTag on String {
  String callValue(String path, int unix) {
    final callKey = Uint8List.fromList(base64Decode(this))
        ._expand(const [], "island/v1 calls");
    final tag = Hmac(sha256, callKey).convert([
      ...utf8.encode("island/v1 call"),
      0,
      ...utf8.encode(path),
      0,
      ...utf8.encode("$unix"),
    ]);
    return "$unix.$tag";
  }
}

extension RejoinProof on String {
  List<int> rejoinProof(String publicKey, int issued) =>
      Hmac(sha256, base64Decode(this)).convert([
        ...utf8.encode("island/v1 rejoin"),
        0,
        ...utf8.encode(publicKey),
        0,
        ...utf8.encode("$issued"),
      ]).bytes;
}

extension ThrowawayKey on Random {
  String get throwawayKey =>
      base64Encode(List.generate(32, (_) => nextInt(256)));
}
