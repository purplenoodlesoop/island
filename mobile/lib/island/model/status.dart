import "dart:convert";

import "package:fast_immutable_collections/fast_immutable_collections.dart";
import "package:freezed_annotation/freezed_annotation.dart";
import "package:island/island/model/heard.dart";
import "package:island/island/model/ladder.dart";
import "package:island/island/model/plan.dart";
import "package:island/island/model/served.dart";
import "package:island/lock/model/roster_check.dart";

part "status.freezed.dart";

@freezed
abstract class FellowStatus with _$FellowStatus {
  const factory FellowStatus({
    required String name,
    required String address,
    required String publicKey,
    required bool direct,
    @Default(false) bool online,
    String? endpoint,
    @Default(0) int heard,
    @Default(false) bool machine,
    @Default(false) bool paired,
    @Default(true) bool reachable,
    @Default(false) bool throughEdge,
  }) = _FellowStatus;

  const FellowStatus._();

  static FellowStatus? fromMessage(Object? message) => switch (message) {
    {
      "name": final String name,
      "address": final String address,
      "publicKey": final String publicKey,
      "direct": final bool direct,
    } =>
      FellowStatus(
        name: name,
        address: address,
        publicKey: publicKey,
        direct: direct,
        online: message["online"] == true,
        endpoint: message["endpoint"] as String?,
        heard: message["heard"] as int? ?? 0,
        machine: message["machine"] == true,
        paired: message["paired"] == true,
        reachable: message["reachable"] != false,
        throughEdge: message["throughEdge"] == true,
      ),
    _ => null,
  };

  Map<String, Object?> get message => {
    "name": name,
    "address": address,
    "publicKey": publicKey,
    "direct": direct,
    "online": online,
    "endpoint": endpoint,
    "heard": heard,
    "machine": machine,
    "paired": paired,
    "reachable": reachable,
    "throughEdge": throughEdge,
  };
}

typedef Restart = ({int attempt, bool starting, int retryAt});

const Restart noRestart = (attempt: 0, starting: false, retryAt: 0);

@freezed
sealed class Status with _$Status {
  const factory Status.stopped() = StatusStopped;

  const factory Status.working(String what) = StatusWorking;

  const factory Status.running({
    required String address,
    String? hub,
    @Default(0) int hubHeard,
    @Default(false) bool home,
    @Default(false) bool seen,
    String? edge,
    @Default(0) int edgeHeard,
    @Default(IListConst<FellowStatus>([])) IList<FellowStatus> fellows,
    @Default(IMapConst<String, int>({})) IMap<String, int> homeHeard,
    @Default(IListConst<Served>([])) IList<Served> services,
    String? hubName,
    String? failure,
    String? pairing,
    @Default(false) bool starting,
    @Default(0) int attempt,
    @Default(0) int retryAt,
  }) = StatusRunning;

  const Status._();

  static const savedAs = "status";

  static const asked = "status";

  factory Status.saved(String text) {
    final Object? decoded;
    try {
      decoded = jsonDecode(text);
    } on FormatException {
      return const Status.stopped();
    }
    return switch (Status.fromMessage(decoded)) {
      final StatusRunning running => running.copyWith(
        home: running.hubHeard.fresh,
      ),
      final other => other,
    };
  }

  factory Status.fromMessage(Object? message) => switch (message) {
    {"address": final String address, "fellows": final List<Object?> fellows} =>
      Status.running(
        address: address,
        hub: message["hub"] as String?,
        hubName: message["hubName"] as String?,
        hubHeard: message["hubHeard"] as int? ?? 0,
        home: message["home"] == true,
        seen: message["seen"] == true,
        edge: message["edge"] as String?,
        edgeHeard: message["edgeHeard"] as int? ?? 0,
        failure: message["failure"] as String?,
        pairing: message["pairing"] as String?,
        starting: message["starting"] == true,
        attempt: message["attempt"] as int? ?? 0,
        retryAt: message["retryAt"] as int? ?? 0,
        fellows: fellows.map(FellowStatus.fromMessage).nonNulls.toIList(),
        homeHeard: switch (message["homeHeard"]) {
          final Map<String, Object?> heard => {
            for (final MapEntry(:key, :value) in heard.entries)
              if (value case final int at) key: at,
          }.lock,
          _ => const IMapConst<String, int>({}),
        },
        services: switch (message["services"]) {
          final List<Object?> listed =>
            listed.map(Served.fromMessage).nonNulls.toIList(),
          _ => const IListConst<Served>([]),
        },
      ),
    _ => const Status.stopped(),
  };
}

extension PlanMessage on Plan {
  Map<String, Object?> message({
    String? failure,
    String? pairing,
    Restart restart = noRestart,
  }) => {
    "address": address,
    "hub": hubReach,
    "hubName": hubName,
    "hubHeard": heard[hub.publicKey] ?? 0,
    "home": hubFresh,
    "seen": hubSeen,
    "edge": edge.endpoint,
    "edgeHeard": heard[edge.publicKey] ?? 0,
    "failure": failure,
    "pairing": pairing,
    "starting": restart.starting,
    "attempt": restart.attempt,
    "retryAt": restart.retryAt,
    "homeHeard": homeHeard.unlock,
    "services": [for (final service in services) service.message],
    "fellows": [
      for (final fellow in neighbours)
        FellowStatus(
          name: fellow.name,
          address: fellow.address,
          publicKey: fellow.publicKey,
          direct: direct.contains(fellow.publicKey),
          online: listedFresh && listed.contains(fellow.publicKey),
          throughEdge: throughEdge(fellow),
          endpoint: fellow.reach,
          heard: heard[fellow.publicKey] ?? 0,
          machine: fellow.machine,
          paired: fellow.presharedKey.wireGuardKey,
          reachable: switch (fellow.reach) {
            final String endpoint when endpoint.lan => Ladder.reaches(
              Ladder.addresses(locals),
              endpoint,
            ),
            final String endpoint => Ladder.carries(
              Ladder.addresses(locals),
              endpoint,
            ),
            null => true,
          },
        ).message,
    ],
  };
}
