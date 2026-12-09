import "package:caffeine/caffeine.dart";
import "package:fast_immutable_collections/fast_immutable_collections.dart";
import "package:flutter_caffeine/flutter_caffeine.dart";
import "package:flutter_test/flutter_test.dart";
import "package:island/app/theme.dart";
import "package:island/follow/follower.dart";
import "package:island/gen/island/v1/island.pb.dart";
import "package:island/island/model/deployment.dart";
import "package:island/island/model/status.dart";
import "package:island/island/store/following.dart";
import "package:island/island/widget/island_list.dart";
import "package:island/island/widget/island_row.dart";
import "package:material_ui/material_ui.dart";

const _own = "own=";

const _at = Deployment(
  host: "203.0.113.3",
  port: 7443,
  certificate: "",
  hubKey: "hub=",
  hubAddress: "10.20.0.1",
  edgeKey: "edge=",
  edgeAddress: "10.20.0.3",
  edgeName: "netcup",
  edgePort: 51820,
  prefix: 24,
  coordinatorPort: 7400,
  edgeKem: "",
  hubSigning: HubSigning(ed25519: "", mlDsa: ""),
  poolFirst: "10.20.0.20",
  poolLast: "10.20.0.99",
  machines: IListConst([
    MachinePin(address: "10.20.0.5", publicKey: "forge=", name: "forge"),
    MachinePin(address: "10.20.0.6", publicKey: "hetzner=", name: "hetzner"),
  ]),
);

const _status = StatusRunning(
  address: "10.20.0.21",
  hubName: "home",
  fellows: IListConst([
    FellowStatus(
      name: "forge",
      address: "10.20.0.5",
      publicKey: "forge=",
      direct: true,
      endpoint: "203.0.113.5:51820",
      machine: true,
    ),
    FellowStatus(
      name: "laptop",
      address: "10.20.0.22",
      publicKey: "laptop=",
      direct: true,
      online: true,
      endpoint: "203.0.113.7:51820",
    ),
    FellowStatus(
      name: "phone",
      address: "10.20.0.23",
      publicKey: "phone=",
      direct: false,
      online: true,
    ),
  ]),
);

Admitted _admitted(String name, String publicKey, String address) =>
    Admitted(name: name, publicKey: publicKey, address: address);

final _roster = Roster(
  members: [
    _admitted("mac", _own, "10.20.0.21"),
    _admitted("laptop", "laptop=", "10.20.0.22"),
    _admitted("phone", "phone=", "10.20.0.23"),
    _admitted("tablet", "tablet=", "10.20.0.24"),
  ],
);

Store<T> _fixed<T>(T value) =>
    Store<T>.accum((_) => value, debugLabel: "fixed$T");

Widget _list({required bool withRoster, required bool isApproved}) =>
    Caffeine(
      scopeFactory: (_) => Scope(
        overrides: {
          MappingStoreOverride(from: following, to: _fixed<Status>(_status)),
          MappingStoreOverride(from: deployment, to: _fixed<Deployment?>(_at)),
          MappingStoreOverride(from: ownKey, to: _fixed<String?>(_own)),
          MappingStoreOverride(from: approved, to: _fixed(isApproved)),
          MappingStoreOverride(
            from: trusted,
            to: _fixed<({SignedRoster signed, Roster roster})?>(
              withRoster ? (signed: SignedRoster(), roster: _roster) : null,
            ),
          ),
        },
      ),
      child: MaterialApp(
        theme: lightTheme,
        home: const Scaffold(body: SingleChildScrollView(child: IslandList())),
      ),
    );

extension on WidgetTester {
  List<String> get greyLines => [
    for (final text in widgetList<SelectableText>(find.byType(SelectableText)))
      ?text.textSpan?.toPlainText(),
  ];

  List<String> get names => [
    for (final row in widgetList<IslandRow>(find.byType(IslandRow))) row.name,
  ];
}

void main() {
  testWidgets("each row says what it is", (tester) async {
    await tester.pumpWidget(_list(withRoster: true, isApproved: true));
    await tester.pump();
    expect(tester.names, [
      "mac (this device)",
      "home",
      "netcup",
      "forge",
      "hetzner",
      "laptop",
      "phone",
      "tablet",
    ]);
    expect(tester.greyLines, [
      "Device · On",
      "Hub · Direct · address not known yet · no answer yet",
      "Edge · Direct, control only · no answer yet",
      "Server · Direct · 203.0.113.5:51820 · no answer yet",
      "Server · Via home · home is not answering",
      "Device · Direct · 203.0.113.7:51820 · no answer yet",
      "Device · Via home · no pair key yet",
      "Device · Offline · not seen by home lately",
    ]);
    final forge = tester
        .widgetList<IslandRow>(find.byType(IslandRow))
        .firstWhere((row) => row.name == "forge");
    expect(forge.codes, {"203.0.113.5:51820"});
  });

  testWidgets("without a roster, fellows and a waiting device still say "
      "what they are", (tester) async {
    await tester.pumpWidget(_list(withRoster: false, isApproved: false));
    await tester.pump();
    final lines = tester.greyLines;
    expect(lines.first, "Device · Waiting for approval");
    expect(lines.sublist(5), [
      "Device · Direct · 203.0.113.7:51820 · no answer yet",
      "Device · Via home · no pair key yet",
    ]);
  });
}
