import "package:caffeine/caffeine.dart";
import "package:flutter_caffeine/flutter_caffeine.dart";
import "package:island/app/island_mark.dart";
import "package:island/app/name.dart";
import "package:island/app/screen_body.dart";
import "package:island/follow/follower.dart";
import "package:island/island/widget/home_status.dart";
import "package:island/island/widget/island_list.dart";
import "package:island/members/store/lock.dart";
import "package:island/members/store/members.dart";
import "package:island/members/widget/members_screen.dart";
import "package:island/ssh/widget/ssh_notice.dart";
import "package:island/update/widget/update_notice.dart";
import "package:material_ui/material_ui.dart";

class HomeScreen extends StatelessWidget {
  const HomeScreen({super.key});

  @override
  Widget build(BuildContext context) => const Scaffold(
    body: ScreenBody(
      children: [
        _Header(),
        UpdateNotice(),
        SizedBox(height: 32),
        HomeStatus(),
        SizedBox(height: 32),
        IslandList(),
        SshNotice(),
      ],
    ),
  );
}

class _Header extends StatelessWidget {
  const _Header();

  @override
  Widget build(BuildContext context) {
    final full = context.state(approved) || context.state(canSign);
    return SizedBox(
      height: 44,
      child: Row(
        children: [
          const IslandMark(),
          const SizedBox(width: 10),
          Text(appName, style: Theme.of(context).textTheme.titleMedium),
          const Spacer(),
          if (full)
            IconButton(
              tooltip: "Your devices",
              icon: const Icon(Icons.devices_outlined),
              onPressed: () {
                rosterAsked(Caffeine.of(context));
                Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => const MembersScreen(),
                  ),
                );
              },
            ),
        ],
      ),
    );
  }
}
