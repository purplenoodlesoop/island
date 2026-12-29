import "package:island/island/model/heard.dart";
import "package:island/island/model/ladder.dart";
import "package:island/island/model/status.dart";

extension LinkFacts on FellowStatus {
  List<String> facts([int fromHome = 0]) => switch (this) {
    FellowStatus(direct: true, throughEdge: true) => [
      "Through the edge, sealed",
      heard.answer,
    ],
    FellowStatus(direct: true, :final endpoint) => [
      "Direct",
      ?endpoint?.shown,
      heard.answer,
    ],
    FellowStatus(paired: true, reachable: true, :final String endpoint)
        when fromHome > 0 =>
      fromHome.throughHome("direct to ${endpoint.shown} not answering"),
    _ when fromHome > 0 => fromHome.throughHome(),
    FellowStatus(online: false) => ["Offline", "not seen by home lately"],
    FellowStatus(paired: false) => ["Via home", "no pair key yet"],
    FellowStatus(reachable: true, :final String endpoint) => [
      "Via home",
      "direct to ${endpoint.shown} not answering",
    ],
    FellowStatus(endpoint: String()) => ["Via home"],
    _ => ["Via home", "no address outside home"],
  };
}

extension ThroughHome on int {
  List<String> throughHome([String? attempt]) => fresh
      ? ["Via home", ?attempt, "heard ${ago ?? "just now"}"]
      : ["Offline since $since"];
}

extension EndpointShown on String {
  String get shown => lan ? "$this (local)" : this;
}

extension HeardAnswer on int {
  String get answer => ago ?? "no answer yet";
}
