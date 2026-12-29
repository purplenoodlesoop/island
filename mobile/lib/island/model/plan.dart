import "dart:io";

import "package:fast_immutable_collections/fast_immutable_collections.dart";
import "package:freezed_annotation/freezed_annotation.dart";
import "package:island/follow/directory.dart";
import "package:island/gen/island/v1/island.pb.dart";
import "package:island/island/model/deployment.dart";
import "package:island/island/model/kept_hub.dart";
import "package:island/island/model/ladder.dart";
import "package:island/island/model/served.dart";
import "package:island/lock/model/roster_check.dart";

part "plan.freezed.dart";

@freezed
abstract class Side with _$Side {
  const factory Side({
    required String publicKey,
    required String presharedKey,
    required IList<String> allowedIps,
    String? endpoint,
  }) = _Side;
}

@freezed
abstract class Fellow with _$Fellow {
  const factory Fellow({
    required String name,
    required String address,
    required String publicKey,
    required String presharedKey,
    String? endpoint,
    @Default(false) bool machine,
    @Default(IListConst<String>([])) IList<String> candidates,
    Trial? trial,
    DateTime? leftAt,
  }) = _Fellow;

  const Fellow._();

  String? get reach => trial?.chosen ?? endpoint;

  bool heardSince(int handshake) => switch (leftAt) {
    final DateTime left => DateTime.fromMillisecondsSinceEpoch(
      handshake,
    ).isAfter(left),
    null => true,
  };

  Ladder? _ladder(Iterable<String> own, String? door) => door == null
      ? Ladder.of(own, endpoint, candidates)
      : Ladder.past(own, candidates, door);

  Fellow restarted(
    Iterable<String> own,
    DateTime now, {
    DateTime? left,
    String? door,
  }) => copyWith(
    trial: switch (_ladder(own, door)) {
      final Ladder ladder => Trial(ladder: ladder, index: 0, since: now),
      null => null,
    },
    leftAt: left,
  );

  Fellow tried(
    Iterable<String> own,
    int handshake,
    DateTime now, [
    String? door,
  ]) => copyWith(trial: Trial.step(now, handshake, _ladder(own, door), trial));
}

@freezed
abstract class Plan with _$Plan {
  const factory Plan({
    required String privateKey,
    required String address,
    required int prefix,
    required String dns,
    required Side hub,
    required Side edge,
    @Default(IListConst<Fellow>([])) IList<Fellow> neighbours,
    @Default(ISetConst<String>({})) ISet<String> direct,
    @Default(false) bool hubFresh,
    @Default(false) bool hubSeen,
    DateTime? hubLast,
    @Default(false) bool standby,
    @Default(IMapConst<String, int>({})) IMap<String, int> doors,
    @Default(IMapConst<String, int>({})) IMap<String, int> heard,
    @Default(IMapConst<String, int>({})) IMap<String, int> homeHeard,
    @Default(IListConst<Served>([])) IList<Served> services,
    String? hubName,
    @Default(ISetConst<String>({})) ISet<String> listed,
    @Default(false) bool listedFresh,
    DateTime? locatedAt,
    @Default(IListConst<String>([])) IList<String> locals,
    @Default(IListConst<String>([])) IList<String> hubLocals,
    DateTime? hubListedAt,
    DateTime? upAt,
    String? hubLocal,
    DateTime? hubSince,
    @Default(IMapConst<String, String>({})) IMap<String, String> hubSilent,
    DateTime? hubBack,
    IList<String>? ownListed,
    String? ownSeen,
    @Default("") String start,
    @Default(IMapConst<String, String>({})) IMap<String, String> starts,
  }) = _Plan;

  const Plan._();

  static const freshFor = Duration(seconds: 180);

  static String endpointOf(String host, int port) =>
      host.contains(":") ? "[$host]:$port" : "$host:$port";

  static String? endpointFrom(String host, int port) =>
      InternetAddress.tryParse(host) == null || port < 1 || port > 65535
      ? null
      : endpointOf(host, port);

  Plan movedHub(String endpoint) =>
      copyWith(hub: hub.copyWith(endpoint: endpoint));

  String? get hubReach => hubLocal ?? hub.endpoint;

  String under(String candidate) =>
      (Ladder.networks(locals, candidate).toList()..sort()).join(",");

  Plan hubChosen(DateTime now) {
    final mine = Ladder.addresses(locals);
    final silent = hubSilent.removeWhere(
      (candidate, was) =>
          !hubLocals.contains(candidate) || was != under(candidate),
    );
    final kept = switch (hubLocal) {
      final String local
          when !hubLocals.contains(local) || !Ladder.reaches(mine, local) =>
        copyWith(hubLocal: null, hubSince: null, hubSilent: silent),
      _ => copyWith(hubSilent: silent),
    };
    if (kept.hubLocal != null) {
      return kept;
    }
    final near = kept._hubNear(now);
    return near.isEmpty
        ? kept
        : kept.copyWith(hubLocal: near.first, hubSince: now);
  }

  static const keptFor = Duration(days: 30);

  bool hubListedFresh(DateTime now) => switch (hubListedAt) {
    final DateTime at => now.difference(at) < listedFor,
    null => true,
  };

  bool _hubKeptUsable(DateTime now) => switch (hubListedAt) {
    final DateTime at => now.difference(at) <= keptFor,
    null => false,
  };

  DateTime? get _hubQuietFrom => switch (heard[hub.publicKey] ?? 0) {
    final int last when last > 0 => DateTime.fromMillisecondsSinceEpoch(last),
    _ => upAt,
  };

  bool _hubQuiet(DateTime now) => switch (_hubQuietFrom) {
    final DateTime from => now.difference(from) >= freshFor,
    null => false,
  };

  Iterable<String> _hubReachable() {
    final mine = Ladder.addresses(locals);
    return hubLocals.where(
      (candidate) =>
          Ladder.reaches(mine, candidate) &&
          !mine.any((own) => own == candidate.endpointHost) &&
          !hubSilent.containsKey(candidate),
    );
  }

  Iterable<String> _hubNear(DateTime now) =>
      hubListedFresh(now) || (_hubKeptUsable(now) && _hubQuiet(now))
      ? _hubReachable()
      : const [];

  DateTime? get _hubKeptDue => switch (_hubQuietFrom) {
    final DateTime from => from.add(freshFor),
    null => null,
  };

  DateTime? hubDue(DateTime now) =>
      hubLocal == null &&
          !hubListedFresh(now) &&
          _hubKeptUsable(now) &&
          _hubReachable().isNotEmpty
      ? _hubKeptDue
      : null;

  Plan cameUp(DateTime now) => copyWith(upAt: now);

  Plan remembered(KeptHub? kept) => switch ((kept, hubListedAt)) {
    (null, _) => this,
    (final KeptHub kept, final DateTime at) when !kept.listedAt.isAfter(at) =>
      this,
    (final KeptHub kept, _) => copyWith(
      hubLocals: kept.candidates,
      hubListedAt: kept.listedAt,
    ),
  };

  KeptHub? get hubKept => switch (hubListedAt) {
    final DateTime at => KeptHub(listedAt: at, candidates: hubLocals),
    null => null,
  };

  String? get hubLastKnown => switch ((hubLocal, hubSince, hubListedAt)) {
    (final String local, final DateTime since, final DateTime at)
        when !since.isBefore(at.add(listedFor)) =>
      "home silent for ${freshFor.inSeconds} s: trying home's last known "
          "address $local (listed ${PlanChanges.ago(since.difference(at))})",
    _ => null,
  };

  Plan _hubLeft(String local, DateTime now) => copyWith(
    hubLocal: null,
    hubSince: null,
    hubSilent: hubSilent.add(local, under(local)),
    hubBack: now,
  );

  Plan hubHeard(int millis, DateTime now) {
    if (hubLocal case final String local when !_hubAnswered(millis, now)) {
      return _hubLeft(local, now);
    }
    final last = DateTime.fromMillisecondsSinceEpoch(millis);
    return switch (hubBack) {
      final DateTime back
          when hubLocal == null &&
              hubSilent.isNotEmpty &&
              now.difference(last.isAfter(back) ? last : back) >= freshFor =>
        copyWith(hubSilent: const IMapConst({}), hubBack: null).hubChosen(now),
      _ when hubLocal == null && !hubListedFresh(now) => hubChosen(now),
      _ => this,
    };
  }

  Plan unheard(DateTime now) => switch (hubLocal) {
    final String local when !_hubAnswered(heard[hub.publicKey] ?? 0, now) =>
      _hubLeft(local, now),
    _ => this,
  };

  /// Whether home has not answered for three minutes, counted from the tunnel
  /// coming up when it never did. Only then does the edge stand in for it,
  /// whatever the edge says. A peer that is set again forgets its handshake,
  /// so the last one is kept here.
  DateTime? get _standbyFrom => switch ((hubLast, upAt)) {
    (final DateTime last, final DateTime up) =>
      (last.isAfter(up) ? last : up).add(freshFor),
    (final DateTime? last, final DateTime? up) => (last ?? up)?.add(freshFor),
  };

  /// The edge's port behind which the neighbour is while home is silent, on the
  /// address that the edge's own link has: the edge names no other.
  String? door(String publicKey) => standby ? _door(publicKey) : null;

  String? _door(String publicKey) =>
      switch ((doors[publicKey], edge.endpoint)) {
        (final int port, final String at) when port > 0 && port <= 65535 =>
          "${at.substring(0, at.lastIndexOf(":"))}:$port",
        _ => null,
      };

  bool throughEdge(Fellow fellow) =>
      standby &&
      fellow.reach != null &&
      fellow.reach == _door(fellow.publicKey);

  Plan opened(IMap<String, int> doors, DateTime now) => doors == this.doors
      ? this
      : copyWith(doors: doors)
            ._left(
              neighbours.where(
                (fellow) =>
                    throughEdge(fellow) &&
                    doors[fellow.publicKey] != this.doors[fellow.publicKey],
              ),
              now,
            )
            .routed(heard.unlock, now);

  /// Home answers again, or falls silent. The links through the edge end at
  /// once when it does.
  Plan _stood(bool silent, DateTime now) => silent == standby
      ? this
      : copyWith(standby: silent)._left(neighbours.where(throughEdge), now);

  Plan _left(Iterable<Fellow> gone, DateTime now) {
    final left = gone.map((fellow) => fellow.publicKey).toISet();
    return copyWith(
      neighbours: neighbours
          .map(
            (fellow) => left.contains(fellow.publicKey)
                ? fellow.restarted(
                    locals,
                    now,
                    left: now,
                    door: door(fellow.publicKey),
                  )
                : fellow,
          )
          .toIList(),
      direct: direct.removeAll(left),
    );
  }

  int get listenPort => 51820 + (int.tryParse(address.split(".").last) ?? 0);

  ISet<String> startedAgain(Located seen) => {
    for (final MapEntry(:key, :value) in (seen.starts ?? const {}).entries)
      if (value.isNotEmpty &&
          (starts[key] ?? "").isNotEmpty &&
          starts[key] != value)
        key,
  }.toISet();

  ISet<String> firstStarted(Located seen) => {
    for (final MapEntry(:key, :value) in (seen.starts ?? const {}).entries)
      if (value.isNotEmpty && starts[key] == "") key,
  }.toISet();

  Plan located(
    Located seen, {
    Iterable<MachinePin> machines = const [],
    Map<String, String> kept = const {},
    String? own,
  }) {
    final moved = seen.hub == null ? this : movedHub(seen.hub!);
    final local = seen.candidates;
    final ownCandidates = switch ((own, local)) {
      (final String key, final Map<String, List<String>> listed) =>
        (listed[key] ?? const <String>[]).toIList(),
      _ => null,
    };
    final ownEndpoint = own == null ? null : seen.endpoints[own];
    final itself =
        (ownCandidates != null &&
            ownListed != null &&
            ownListed!.toISet() != ownCandidates.toISet()) ||
        Ladder.roamed(ownSeen, ownEndpoint);
    final known = {for (final fellow in neighbours) fellow.publicKey: fellow};
    final members = neighbours.where((fellow) => !fellow.machine).map((fellow) {
      final listed = local?[fellow.publicKey] ?? const <String>[];
      final candidates = local == null || listed.isEmpty
          ? fellow.candidates
          : listed.toIList();
      return fellow.copyWith(
        endpoint: Ladder.observed(seen.endpoints[fellow.publicKey], candidates),
        candidates: candidates,
      );
    });
    final taking = local == null
        ? neighbours.where((fellow) => fellow.machine)
        : machines
              .where((pin) => seen.endpoints.containsKey(pin.publicKey))
              .map(
                (pin) =>
                    (known[pin.publicKey] ??
                            Fellow(
                              name: pin.name.isEmpty ? "Machine" : pin.name,
                              address: pin.address,
                              publicKey: pin.publicKey,
                              presharedKey: kept[pin.publicKey] ?? "",
                              machine: true,
                            ))
                        .copyWith(
                          endpoint: Ladder.observed(
                            seen.endpoints[pin.publicKey],
                            local[pin.publicKey] ?? const <String>[],
                          ),
                          candidates: (local[pin.publicKey] ?? const <String>[])
                              .toIList(),
                        ),
              );
    final after = [...members, ...taking];
    final again = startedAgain(seen);
    final shifted = {
      for (final fellow in after)
        if (known[fellow.publicKey] case final Fellow before
            when direct.contains(fellow.publicKey) &&
                (itself ||
                    again.contains(fellow.publicKey) ||
                    local != null &&
                        before.candidates.isNotEmpty &&
                        before.candidates.toISet() !=
                            fellow.candidates.toISet() ||
                    Ladder.roamed(before.endpoint, fellow.endpoint)))
          fellow.publicKey,
    }.toISet();
    return moved
        .copyWith(
          neighbours: after
              .map(
                (fellow) => shifted.contains(fellow.publicKey)
                    ? fellow.restarted(locals, seen.at, left: seen.at)
                    : fellow,
              )
              .toIList(),
          direct: direct.removeAll(shifted),
          listed: {
            ...seen.endpoints.keys.where(
              (key) =>
                  local != null || !machines.any((pin) => pin.publicKey == key),
            ),
            if (local == null) ...taking.map((fellow) => fellow.publicKey),
          }.toISet(),
          listedFresh: true,
          ownListed: ownCandidates ?? ownListed,
          ownSeen: ownEndpoint ?? ownSeen,
          starts:
              seen.starts
                  ?.map(
                    (key, value) => MapEntry(
                      key,
                      value.isEmpty ? starts[key] ?? value : value,
                    ),
                  )
                  .lock ??
              starts,
          locatedAt: seen.at,
          homeHeard: seen.homeHeard?.lock ?? homeHeard,
          services: seen.services?.lock ?? services,
          hubName: seen.hubName ?? hubName,
          hubLocals: seen.hubCandidates?.toIList() ?? hubLocals,
          hubListedAt: seen.hubCandidates == null
              ? hubListedAt
              : seen.hubListedAt ?? seen.at,
        )
        .hubChosen(seen.at);
  }

  Plan unconfirmed(String key, DateTime now) => direct.contains(key)
      ? copyWith(
          neighbours: neighbours
              .map(
                (fellow) => fellow.publicKey == key
                    ? fellow.restarted(locals, now, left: now)
                    : fellow,
              )
              .toIList(),
          direct: direct.remove(key),
        )
      : this;

  /// The neighbour goes through home until a handshake comes, for which its
  /// peer begins anew at the address it was reached at. With a new start all
  /// of them do, since each that hears of it gives up its own direct link here,
  /// and takes nothing over it until then.
  Plan unanswered(String key, DateTime now, {String? start}) {
    final left = start == null ? {key}.lock : direct;
    return copyWith(
      neighbours: neighbours
          .map(
            (fellow) => left.contains(fellow.publicKey)
                ? fellow.copyWith(leftAt: now)
                : fellow,
          )
          .toIList(),
      direct: direct.removeAll(left),
      start: start ?? this.start,
    );
  }

  Plan sited(IList<String> own, [DateTime? at]) =>
      copyWith(locals: own).hubChosen(at ?? DateTime.now());

  Moved moved(Iterable<String> before, IList<String> own, DateTime now) {
    bool left(String? endpoint) {
      final then = Ladder.networks(before, endpoint);
      return then.isNotEmpty &&
          then.intersection(Ladder.networks(own, endpoint)).isEmpty;
    }

    bool joined(String endpoint) => Ladder.networks(
      own,
      endpoint,
    ).difference(Ladder.networks(before, endpoint)).isNotEmpty;
    final keyed = neighbours.where(
      (fellow) => fellow.presharedKey.wireGuardKey,
    );
    final gone = keyed
        .where((fellow) => left(fellow.reach))
        .map((fellow) => fellow.publicKey)
        .toISet();
    final back = keyed
        .where(
          (fellow) =>
              !gone.contains(fellow.publicKey) &&
              Ladder.networks(own, fellow.reach).isEmpty &&
              fellow.candidates.any(joined),
        )
        .map((fellow) => fellow.publicKey)
        .toISet();
    return Moved(
      plan: copyWith(
        locals: own,
        hubLocal: left(hubLocal) ? null : hubLocal,
        hubSince: left(hubLocal) ? null : hubSince,
        neighbours: neighbours
            .map(
              (fellow) => gone.contains(fellow.publicKey)
                  ? fellow.restarted(
                      own,
                      now,
                      left: now,
                      door: door(fellow.publicKey),
                    )
                  : back.contains(fellow.publicKey)
                  ? fellow.restarted(own, now, door: door(fellow.publicKey))
                  : fellow,
            )
            .toIList(),
        direct: direct.removeAll(gone),
      ).hubChosen(now),
      home: neighbours
          .where((fellow) => direct.contains(fellow.publicKey))
          .where((fellow) => gone.contains(fellow.publicKey))
          .map((fellow) => fellow.name)
          .toIList(),
      back: neighbours
          .where((fellow) => back.contains(fellow.publicKey))
          .map((fellow) => fellow.name)
          .toIList(),
    );
  }

  Plan repinned(Deployment at) => copyWith(
    prefix: at.prefix,
    dns: at.hubAddress,
    hub: hub.copyWith(publicKey: at.hubKey, allowedIps: IList([at.subnet])),
    edge: edge.copyWith(
      publicKey: at.edgeKey,
      allowedIps: IList(["${at.edgeAddress}/32"]),
      endpoint: Plan.endpointOf(at.host, at.edgePort),
    ),
    neighbours: neighbours
        .where(
          (fellow) =>
              !fellow.machine ||
              at.machines.any((pin) => pin.publicKey == fellow.publicKey),
        )
        .toIList(),
  );

  Plan rekeyedEdge(String key) =>
      copyWith(edge: edge.copyWith(presharedKey: key));

  Plan rekeyedHub(String key) => copyWith(hub: hub.copyWith(presharedKey: key));

  Plan rekeyedFellow(String publicKey, String key) => copyWith(
    neighbours: neighbours
        .map(
          (fellow) => fellow.publicKey == publicKey
              ? fellow.copyWith(presharedKey: key)
              : fellow,
        )
        .toIList(),
  );

  Plan met(IList<Fellow> met, [Map<String, String> kept = const {}]) {
    final known = {for (final fellow in neighbours) fellow.publicKey: fellow};
    return copyWith(
      neighbours: [
        ...met.map(
          (fellow) => fellow.copyWith(
            presharedKey:
                known[fellow.publicKey]?.presharedKey.nonEmpty ??
                kept[fellow.publicKey] ??
                fellow.presharedKey,
            endpoint: known[fellow.publicKey]?.endpoint ?? fellow.endpoint,
            candidates:
                known[fellow.publicKey]?.candidates ?? fellow.candidates,
            trial: known[fellow.publicKey]?.trial,
            leftAt: known[fellow.publicKey]?.leftAt,
          ),
        ),
        ...neighbours.where((fellow) => fellow.machine),
      ].toIList(),
      direct: direct.intersection(
        {
          ...met.map((neighbour) => neighbour.publicKey),
          ...neighbours
              .where((fellow) => fellow.machine)
              .map((fellow) => fellow.publicKey),
        }.toISet(),
      ),
    );
  }

  Plan routed(Map<String, int> handshakes, DateTime now) {
    final home = handshakes[hub.publicKey] ?? 0;
    final last = home > 0 ? DateTime.fromMillisecondsSinceEpoch(home) : hubLast;
    final heard = copyWith(hubLast: last);
    final from = heard._standbyFrom;
    return heard
        ._stood(from != null && !now.isBefore(from), now)
        ._routed(handshakes, now);
  }

  Plan _routed(Map<String, int> handshakes, DateTime now) => copyWith(
    neighbours: neighbours
        .map(
          (fellow) => fellow.presharedKey.wireGuardKey
              ? fellow.tried(
                  locals,
                  handshakes[fellow.publicKey] ?? 0,
                  now,
                  door(fellow.publicKey),
                )
              : fellow,
        )
        .toIList(),
    direct: paired
        .where(
          (neighbour) =>
              _fresh(handshakes[neighbour.publicKey] ?? 0, now) &&
              neighbour.heardSince(handshakes[neighbour.publicKey] ?? 0),
        )
        .map((neighbour) => neighbour.publicKey)
        .toISet(),
    hubFresh: _fresh(handshakes[hub.publicKey] ?? 0, now),
    hubSeen: (handshakes[hub.publicKey] ?? 0) > 0,
    heard: handshakes.lock,
    listedFresh: locatedAt != null && now.difference(locatedAt!) < listedFor,
  ).hubHeard(handshakes[hub.publicKey] ?? 0, now);

  static const listedFor = Duration(minutes: 5);

  Iterable<Fellow> get paired => neighbours.where(
    (fellow) =>
        fellow.presharedKey.wireGuardKey &&
        (listedFresh && listed.contains(fellow.publicKey) ||
            door(fellow.publicKey) != null),
  );

  static const hubLocalFor = Duration(seconds: 150);

  bool _hubAnswered(int millis, DateTime now) => switch (hubSince) {
    final DateTime since when hubLocal != null =>
      millis > since.millisecondsSinceEpoch
          ? now.difference(DateTime.fromMillisecondsSinceEpoch(millis)) <
                hubLocalFor
          : now.difference(since) < Trial.tryFor,
    _ => hubLocal == null,
  };

  DateTime? ladderDue(DateTime now) =>
      [
        hubDue(now),
        if (!standby && doors.isNotEmpty) _standbyFrom,
        ...neighbours
            .where((fellow) => fellow.presharedKey.wireGuardKey)
            .map(
              (fellow) => switch ((
                fellow.trial,
                heard[fellow.publicKey] ?? 0,
              )) {
                (null, _) => null,
                (_, final int handshake) when _fresh(handshake, now) => null,
                (final Trial trial, _) => trial.due,
              },
            ),
      ].nonNulls.fold<DateTime?>(
        null,
        (soonest, due) =>
            soonest == null || due.isBefore(soonest) ? due : soonest,
      );

  static ISet<String> alive(Map<String, int> handshakes, DateTime now) => {
    for (final MapEntry(:key, :value) in handshakes.entries)
      if (_fresh(value, now)) key,
  }.toISet();

  static bool _fresh(int millis, DateTime now) =>
      millis > 0 &&
      now.difference(DateTime.fromMillisecondsSinceEpoch(millis)) < freshFor;

  String get config => [
    "[Interface]",
    "PrivateKey = $privateKey",
    "Address = $address/$prefix",
    "ListenPort = $listenPort",
    if (dns.isNotEmpty) "DNS = $dns",
    ..._peer(hub.publicKey, hub.presharedKey, hub.allowedIps, hubReach, 25),
    ..._peer(
      edge.publicKey,
      edge.presharedKey,
      edge.allowedIps,
      edge.endpoint,
      25,
    ),
    for (final neighbour in paired)
      ..._peer(
        neighbour.publicKey,
        neighbour.presharedKey,
        direct.contains(neighbour.publicKey)
            ? IList(["${neighbour.address}/32"])
            : const IListConst([]),
        neighbour.reach,
        25,
      ),
  ].join("\n");

  static List<String> _peer(
    String key,
    String psk,
    IList<String> allowed,
    String? endpoint,
    int keepalive,
  ) => [
    "",
    "[Peer]",
    "PublicKey = $key",
    if (psk.wireGuardKey) "PresharedKey = $psk",
    if (allowed.isNotEmpty) "AllowedIPs = ${allowed.join(", ")}",
    if (endpoint != null && endpoint.isNotEmpty) ...[
      "Endpoint = $endpoint",
      "PersistentKeepalive = $keepalive",
    ],
  ];
}

@freezed
abstract class Moved with _$Moved {
  const factory Moved({
    required Plan plan,
    @Default(IListConst<String>([])) IList<String> home,
    @Default(IListConst<String>([])) IList<String> back,
  }) = _Moved;

  const Moved._();

  static String _names(IList<String> names) => names.length < 2
      ? names.join()
      : "${names.take(names.length - 1).join(", ")} and ${names.last}";

  String get said {
    final parts = [
      if (home.isNotEmpty)
        "${_names(home)} ${home.length == 1 ? "goes" : "go"} through home",
      if (back.length == 1)
        "${_names(back)} tries its local address again"
      else if (back.isNotEmpty)
        "${_names(back)} try their local addresses again",
    ];
    return "network changed: "
        "${parts.isEmpty ? "no direct link depended on it" : parts.join("; ")}";
  }
}

extension PlanChanges on Plan {
  static String short(String key) => key.length > 8 ? key.substring(0, 8) : key;

  static String ago(Duration age) => switch (age) {
    Duration(inDays: final int days) when days > 0 =>
      "$days ${days == 1 ? "day" : "days"} ago",
    Duration(inHours: final int hours) when hours > 0 =>
      "$hours ${hours == 1 ? "hour" : "hours"} ago",
    Duration(:final int inMinutes) =>
      "$inMinutes ${inMinutes == 1 ? "minute" : "minutes"} ago",
  };

  String changesFrom(Plan? before) {
    if (before == null) {
      return "home ${short(hub.publicKey)}, the edge ${short(edge.publicKey)} "
          "and ${paired.length} neighbours";
    }
    final was = {for (final fellow in before.paired) fellow.publicKey: fellow};
    final now = {for (final fellow in paired) fellow.publicKey: fellow};
    String listed(Iterable<String> keys) => keys.map(short).join(", ");
    final added = now.keys.where((key) => !was.containsKey(key));
    final removed = was.keys.where((key) => !now.containsKey(key));
    final rekeyed = now.values.where(
      (fellow) =>
          was[fellow.publicKey] != null &&
          was[fellow.publicKey]!.presharedKey != fellow.presharedKey,
    );
    final moved = now.values.where(
      (fellow) =>
          was[fellow.publicKey] != null &&
          was[fellow.publicKey]!.reach != fellow.reach,
    );
    final rekeyedKeys = listed(rekeyed.map((fellow) => fellow.publicKey));
    final movedKeys = listed(moved.map((fellow) => fellow.publicKey));
    final direct = this.direct.intersection(now.keys.toISet());
    final wasDirect = before.direct.intersection(was.keys.toISet());
    final said = [
      if (before.privateKey != privateKey) "own key changed",
      if (before.address != address) "address now $address",
      if (before.hub.presharedKey != hub.presharedKey) "home's key changed",
      if (before.edge.presharedKey != edge.presharedKey)
        "the edge's key rotated",
      if (before.hubReach != hubReach)
        hubLastKnown ?? "home's endpoint now ${hubReach ?? "unknown"}",
      if (before.edge.endpoint != edge.endpoint)
        "the edge's endpoint now ${edge.endpoint ?? "unknown"}",
      if (added.isNotEmpty)
        "${added.length} neighbours added (${listed(added)})",
      if (removed.isNotEmpty)
        "${removed.length} neighbours removed (${listed(removed)})",
      if (rekeyed.isNotEmpty)
        "keys changed with ${rekeyed.length} neighbours ($rekeyedKeys)",
      if (moved.isNotEmpty) "${moved.length} neighbours moved ($movedKeys)",
      if (direct != wasDirect)
        "direct with ${direct.length} neighbours, was ${wasDirect.length}",
    ];
    return said.isEmpty ? "nothing the tunnel sees changed" : said.join("; ");
  }
}

extension MembershipPlan on Membership {
  Plan? plan(String privateKey, Deployment at) {
    final usable =
        at.inSubnet(address) &&
        edge.presharedKey.wireGuardKey &&
        hub.presharedKey.wireGuardKey;
    return usable
        ? Plan(
            privateKey: privateKey,
            address: address,
            prefix: at.prefix,
            dns: at.hubAddress,
            hub: Side(
              publicKey: at.hubKey,
              presharedKey: hub.presharedKey,
              allowedIps: IList([at.subnet]),
            ),
            edge: Side(
              publicKey: at.edgeKey,
              presharedKey: edge.presharedKey,
              allowedIps: IList(["${at.edgeAddress}/32"]),
              endpoint: Plan.endpointOf(at.host, at.edgePort),
            ),
          )
        : null;
  }
}

extension NeighbourFellow on Neighbour {
  Fellow? fellow(Roster? roster, Deployment at) {
    final admitted = roster?.admitting(publicKey);
    final listed = at.lockdown
        ? admitted
        : Admitted(name: name, publicKey: publicKey, address: address);
    if (listed == null ||
        !at.admissible(listed) ||
        (admitted != null && admitted.address != address)) {
      return null;
    }
    return Fellow(
      name: listed.name,
      address: listed.address,
      publicKey: listed.publicKey,
      presharedKey: "",
    );
  }
}

extension on String {
  String? get nonEmpty => isEmpty ? null : this;
}
