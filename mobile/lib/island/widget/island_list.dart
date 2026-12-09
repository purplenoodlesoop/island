import "package:collection/collection.dart";
import "package:flutter_caffeine/flutter_caffeine.dart";
import "package:island/follow/follower.dart";
import "package:island/gen/island/v1/island.pb.dart";
import "package:island/island/model/facts.dart";
import "package:island/island/model/served.dart";
import "package:island/island/model/status.dart";
import "package:island/island/store/following.dart";
import "package:island/island/widget/island_row.dart";
import "package:island/lock/model/roster_check.dart";
import "package:material_ui/material_ui.dart";

class IslandList extends StatelessWidget {
  const IslandList({super.key});

  @override
  Widget build(BuildContext context) {
    final status = context.state(following);
    final at = context.state(deployment);
    if (status is! StatusRunning || at == null) {
      return const SizedBox.shrink();
    }
    final own = context.state(ownKey);
    final roster = context.state(trusted)?.roster;
    final members = roster?.members.where((each) => each.publicKey != own);
    final mine = own == null ? null : roster?.admitting(own)?.name;
    final machines = {
      for (final fellow in status.fellows)
        if (fellow.machine) fellow.publicKey: fellow,
    };
    int fromHome(String publicKey) =>
        status.home ? status.homeHeard[publicKey] ?? 0 : 0;
    List<Served> servedAt(String address) => [
      for (final service in status.services)
        if (service.address == address) service,
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Text(
            "On your island",
            style: Theme.of(context).textTheme.labelMedium,
          ),
        ),
        const Divider(),
        IslandRow(
          name: "${mine ?? "This device"} (this device)",
          address: status.address,
          state: [
            "Device",
            if (context.state(approved)) "On" else "Waiting for approval",
          ],
          services: servedAt(status.address),
        ),
        _Facts(
          kind: "Hub",
          name: status.hubName ?? "Home",
          address: at.hubAddress,
          facts: [
            "Direct",
            status.hub?.shown ?? "address not known yet",
            status.hubHeard.answer,
          ],
          services: servedAt(at.hubAddress),
        ),
        _Facts(
          kind: "Edge",
          name: at.edgeName.isEmpty ? "Edge" : at.edgeName,
          address: at.edgeAddress,
          facts: [
            "Direct, control only",
            ?status.edge?.shown,
            status.edgeHeard.answer,
          ],
          services: servedAt(at.edgeAddress),
        ),
        for (final machine in at.machines)
          _Facts(
            kind: "Server",
            name: machine.name.isEmpty ? "Machine" : machine.name,
            address: machine.address,
            facts:
                machines[machine.publicKey]?.facts(
                  fromHome(machine.publicKey),
                ) ??
                switch (fromHome(machine.publicKey)) {
                  final heard when heard > 0 => heard.throughHome(),
                  _ => [
                    "Via home",
                    if (status.home)
                      "no address outside home"
                    else
                      "home is not answering",
                  ],
                },
            services: servedAt(machine.address),
          ),
        for (final member in members ?? const <Admitted>[])
          _Member(
            name: member.name,
            address: member.address,
            fellow: status.fellows.firstWhereOrNull(
              (each) => each.publicKey == member.publicKey,
            ),
            fromHome: fromHome(member.publicKey),
            services: servedAt(member.address),
          ),
        if (members == null)
          for (final fellow in status.fellows.where((each) => !each.machine))
            _Member(
              name: fellow.name,
              address: fellow.address,
              fellow: fellow,
              fromHome: fromHome(fellow.publicKey),
              services: servedAt(fellow.address),
            ),
      ],
    );
  }
}

class _Facts extends StatelessWidget {
  const _Facts({
    required this.kind,
    required this.name,
    required this.address,
    required this.facts,
    this.services = const [],
  });

  final String kind;
  final String name;
  final String address;
  final List<String> facts;
  final List<Served> services;

  @override
  Widget build(BuildContext context) => IslandRow(
    name: name,
    address: address,
    state: [kind, ...facts],
    codes: {
      for (final fact in facts)
        if (fact.contains(RegExp(r"\d[.:]\d|\]:"))) fact,
    },
    services: services,
  );
}

class _Member extends StatelessWidget {
  const _Member({
    required this.name,
    required this.address,
    this.fellow,
    this.fromHome = 0,
    this.services = const [],
  });

  final String name;
  final String address;
  final FellowStatus? fellow;
  final int fromHome;
  final List<Served> services;

  @override
  Widget build(BuildContext context) => _Facts(
    kind: "Device",
    name: name,
    address: address,
    facts:
        fellow?.facts(fromHome) ??
        (fromHome > 0
            ? fromHome.throughHome()
            : const ["Offline", "not seen by home lately"]),
    services: services,
  );
}
