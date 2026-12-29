import "package:caffeine/caffeine.dart";
import "package:flutter_caffeine/flutter_caffeine.dart";
import "package:island/app/name.dart";
import "package:island/app/theme.dart";
import "package:island/follow/follower.dart";
import "package:island/island/model/held.dart";
import "package:island/island/store/following.dart";
import "package:island/island/widget/home_screen.dart";
import "package:island/join/widget/join_screen.dart";
import "package:island/update/store/updating.dart";
import "package:material_ui/material_ui.dart";
import "package:molt/molt.dart";

class IslandApp extends StatefulWidget {
  const IslandApp({super.key});

  @override
  State<IslandApp> createState() => _IslandAppState();
}

class _IslandAppState extends State<IslandApp> {
  final _scope = Scope(overrides: updatesAt.isEmpty ? {} : updates);
  late final AppLifecycleListener _lifecycle;

  @override
  void initState() {
    super.initState();
    _scope.read(following);
    followStarted(_scope);
    if (updatesAt.isNotEmpty) {
      _scope
        ..read(tapped)
        ..read(update);
    }
    _lifecycle = AppLifecycleListener(onResume: () => statusAsked(_scope));
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Caffeine(
    scopeFactory: (_) => _scope,
    child: MaterialApp(
      title: appName,
      theme: lightTheme,
      darkTheme: darkTheme,
      home: const _Root(),
    ),
  );
}

class _Root extends StatelessWidget {
  const _Root();

  @override
  Widget build(BuildContext context) => switch (context.state(held)) {
    HeldUnread() => const Scaffold(
      body: Center(child: CircularProgressIndicator()),
    ),
    HeldNone() => const JoinScreen(),
    HeldMember() => const HomeScreen(),
  };
}
