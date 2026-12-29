import "dart:io";

import "package:fast_immutable_collections/fast_immutable_collections.dart";
import "package:freezed_annotation/freezed_annotation.dart";

part "ladder.freezed.dart";

@freezed
abstract class Ladder with _$Ladder {
  const factory Ladder({required IList<String> tries, required String rest}) =
      _Ladder;

  const Ladder._();

  static const most = 8;

  static Ladder? of(
    Iterable<String> own,
    String? public,
    Iterable<String> candidates,
  ) {
    final mine = addresses(own);
    final theirs = candidates.where(
      (candidate) => !mine.any(
        (address) => address.address == candidate.endpointHost?.address,
      ),
    );
    bool close(String candidate) => reaches(mine, candidate);
    final tries = {
      ...theirs.where(close),
      ?observed(public, candidates),
      ...theirs.where(
        (candidate) => !close(candidate) && carries(mine, candidate),
      ),
    }.toIList();
    return tries.isEmpty
        ? null
        : Ladder(
            tries: tries,
            rest: observed(public, candidates) ?? tries.first,
          );
  }

  /// While home is silent, a neighbour is looked for on this network and then
  /// behind the edge's door to it, where both ends rest and so meet.
  factory Ladder.past(
    Iterable<String> own,
    Iterable<String> candidates,
    String door,
  ) {
    final mine = addresses(own);
    bool isOwn(String candidate) => mine.any(
      (address) => address.address == candidate.endpointHost?.address,
    );
    return Ladder(
      tries: {
        ...candidates.where(
          (candidate) => reaches(mine, candidate) && !isOwn(candidate),
        ),
        door,
      }.toIList(),
      rest: door,
    );
  }

  static String? observed(String? endpoint, Iterable<String> candidates) =>
      switch (endpoint) {
        final String seen when seen.lan && !candidates.any(seen.same) => null,
        _ => endpoint,
      };

  static bool carries(Iterable<InternetAddress> mine, String endpoint) =>
      switch (endpoint.endpointHost) {
        final InternetAddress host when mine.isNotEmpty => mine.any(
          (address) => address.type == host.type && !address.isLoopback,
        ),
        _ => true,
      };

  static bool roamed(String? before, String? after) =>
      switch ((before?.endpointHost, after?.endpointHost)) {
        (final InternetAddress was, final InternetAddress now) =>
          !was.private && !now.private && was != now,
        _ => false,
      };

  static IList<InternetAddress> addresses(Iterable<String> own) => own
      .map((site) => InternetAddress.tryParse(site.split(" ").first))
      .nonNulls
      .toIList();

  static ISet<String> networks(Iterable<String> own, String? endpoint) {
    final host = endpoint?.endpointHost;
    return {
      if (host != null)
        for (final site in own)
          if (InternetAddress.tryParse(site.split(" ").first)
              case final InternetAddress address when address.near(host))
            "${address.subnet} ${site.split(" ").skip(1).join(" ")}",
    }.toISet();
  }

  static bool reaches(Iterable<InternetAddress> mine, String endpoint) =>
      switch (endpoint.endpointHost) {
        final InternetAddress host => mine.any((address) => address.near(host)),
        null => false,
      };

  static IList<String> accepted(String subnet, Iterable<String> candidates) {
    final parts = subnet.split("/");
    final island = InternetAddress.tryParse(parts.first);
    final prefix = int.tryParse(parts.last) ?? 24;
    return candidates
        .where((candidate) {
          final host = candidate.endpointHost;
          final port = int.tryParse(candidate.split(":").last) ?? 0;
          return host != null &&
              port > 0 &&
              port <= 65535 &&
              host.local &&
              (island == null || !island.holds(prefix, host));
        })
        .toSet()
        .take(most)
        .toIList();
  }
}

@freezed
abstract class Trial with _$Trial {
  const factory Trial({
    required Ladder ladder,
    required int index,
    required DateTime since,
    @Default(false) bool backstopped,
  }) = _Trial;

  const Trial._();

  // One rung's bounded handshake attempt: WireGuard initiates at once and
  // again every 5 s, so a rung silent for 10 s has failed and the next rung
  // is tried. It ends the attempt; it never schedules one.
  static const tryFor = Duration(seconds: 10);

  // The ladder's one backstop: an exhausted ladder rests on its last rung
  // until an event starts it again (a network change, new candidates, the
  // neighbour starting again), and only if none comes is it walked once more
  // after two minutes; after that it waits for an event.
  static const restFor = Duration(minutes: 2);

  static const freshFor = Duration(seconds: 180);

  DateTime? get due => index < ladder.tries.length
      ? since.add(tryFor)
      : backstopped
      ? null
      : since.add(restFor);

  String get chosen =>
      index < ladder.tries.length ? ladder.tries[index] : ladder.rest;

  static Trial? step(
    DateTime now,
    int handshake,
    Ladder? wanted,
    Trial? previous,
  ) {
    final answered =
        handshake > 0 &&
        now.difference(DateTime.fromMillisecondsSinceEpoch(handshake)) <
            freshFor;
    return switch ((wanted, previous)) {
      (null, _) => null,
      (_, _) when answered => previous,
      (final Ladder ladder, final Trial trial) when trial.ladder == ladder =>
        trial._onward(now),
      (final Ladder ladder, _) => Trial(ladder: ladder, index: 0, since: now),
    };
  }

  Trial _onward(DateTime now) {
    final waited = now.difference(since);
    if (index >= ladder.tries.length) {
      return waited >= restFor && !backstopped
          ? copyWith(index: 0, since: now, backstopped: true)
          : this;
    }
    return waited >= tryFor ? copyWith(index: index + 1, since: now) : this;
  }
}

extension EndpointHost on String {
  InternetAddress? get endpointHost {
    final at = lastIndexOf(":");
    if (at <= 0) {
      return null;
    }
    final host = substring(0, at);
    return InternetAddress.tryParse(
      host.startsWith("[") && host.endsWith("]")
          ? host.substring(1, host.length - 1)
          : host,
    );
  }

  bool get lan => endpointHost?.private ?? false;

  int? get endpointPort => int.tryParse(substring(lastIndexOf(":") + 1));

  bool same(String other) =>
      endpointHost != null &&
      endpointHost == other.endpointHost &&
      endpointPort == other.endpointPort;
}

extension AddressScope on InternetAddress {
  bool get local => switch (rawAddress) {
    [final first, ...] when type == InternetAddressType.IPv6 =>
      first & 0xfe == 0xfc || first & 0xe0 == 0x20,
    _ => private,
  };

  bool get private => switch (rawAddress) {
    [10, _, _, _] => true,
    [172, final b, _, _] => b & 0xf0 == 16,
    [192, 168, _, _] => true,
    [169, 254, _, _] => true,
    [final first, ...] when type == InternetAddressType.IPv6 =>
      first & 0xfe == 0xfc,
    _ => false,
  };

  bool holds(int prefix, InternetAddress address) {
    if (type != address.type) {
      return false;
    }
    final left = rawAddress;
    final right = address.rawAddress;
    return Iterable<int>.generate(left.length).every((index) {
      final bits = (prefix - index * 8).clamp(0, 8);
      final mask = (0xff << (8 - bits)) & 0xff;
      return left[index] & mask == right[index] & mask;
    });
  }

  bool near(InternetAddress theirs) =>
      holds(type == InternetAddressType.IPv4 ? 24 : 64, theirs);

  String get subnet => rawAddress
      .take(type == InternetAddressType.IPv4 ? 3 : 8)
      .map((byte) => byte.toRadixString(16))
      .join(".");
}
