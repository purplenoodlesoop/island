import "package:caffeine/caffeine.dart";
import "package:fast_immutable_collections/fast_immutable_collections.dart";
import "package:flutter_caffeine/flutter_caffeine.dart";
import "package:island/app/details.dart";
import "package:island/app/name.dart";
import "package:island/app/screen_body.dart";
import "package:island/follow/follower.dart";
import "package:island/gen/island/v1/island.pb.dart";
import "package:island/join/model/invitation.dart";
import "package:island/members/model/listing.dart";
import "package:island/members/store/inviting.dart";
import "package:island/members/store/members.dart";
import "package:material_ui/material_ui.dart";
import "package:qr_flutter/qr_flutter.dart";

class InviteScreen extends StatefulWidget {
  const InviteScreen({super.key});

  @override
  State<InviteScreen> createState() => _InviteScreenState();
}

class _InviteScreenState extends State<InviteScreen> {
  @override
  void initState() {
    super.initState();
    final scope = Caffeine.of(context)..read(inviting);
    inviteAsked(scope, "");
  }

  @override
  Widget build(BuildContext context) => InviteView(
    state: context.state(inviting),
    slots: switch (context.state(listing)) {
      ListingListed(:final slots) => slots,
      _ => const IListConst<LimitedSlot>([]),
    },
  );
}

class InviteView extends StatelessWidget {
  const InviteView({required this.state, required this.slots, super.key});

  final Inviting state;

  final IList<LimitedSlot> slots;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text("Add a device")),
    body: switch (state) {
      InvitingIdle() => ScreenBody(
        children: [
          const Spacer(),
          FilledButton(
            onPressed: () => inviteAsked(Caffeine.of(context), ""),
            child: const Text("Make a code"),
          ),
        ],
      ),
      InvitingWorking() => const Center(child: CircularProgressIndicator()),
      InvitingFailed(:final detail, :final slot) => ScreenBody(
        spacing: 8,
        children: [
          Text(
            "Couldn't make a code right now.",
            style: Theme.of(context).textTheme.bodyLarge,
          ),
          Details(detail),
          const Spacer(),
          FilledButton(
            onPressed: () => inviteAsked(Caffeine.of(context), slot ?? ""),
            child: const Text("Try again"),
          ),
        ],
      ),
      InvitingOpen(:final invitation, :final slot) => _Open(
        invitation: invitation,
        slot: slot,
        slots: slots,
      ),
    },
  );
}

class _For extends StatelessWidget {
  const _For({required this.slot, required this.slots});

  final String? slot;

  final IList<LimitedSlot> slots;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        for (final (name, label) in [
          (null, "Any device"),
          for (final each in slots) (each.name, each.name),
        ])
          ChoiceChip(
            label: Text(label),
            selected: slot == name,
            selectedColor: colors.primary.withValues(alpha: 0.12),
            checkmarkColor: colors.primary,
            side: BorderSide(color: colors.outlineVariant),
            onSelected: (_) {
              if (slot != name) {
                inviteAsked(Caffeine.of(context), name ?? "");
              }
            },
          ),
      ],
    );
  }
}

class _Open extends StatelessWidget {
  const _Open({required this.invitation, this.slot, required this.slots});

  final InviteResponse invitation;

  final String? slot;

  final IList<LimitedSlot> slots;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final until = DateTime.fromMillisecondsSinceEpoch(
      invitation.expiresUnix.toInt() * 1000,
    );
    final muted = TextStyle(
      fontSize: 14,
      height: 1.6,
      color: colors.onSurfaceVariant,
    );
    final text = Invitation.payload(
      invitation.code,
      at: context.state(deployment),
    );
    return ScreenBody(
      spacing: 24,
      children: [
        if (slots.isNotEmpty || slot != null) _For(slot: slot, slots: slots),
        Text(
          "Install $appName on the new device, open it and scan this code.",
          style: Theme.of(context).textTheme.bodyLarge
              ?.copyWith(color: colors.onSurfaceVariant),
        ),
        const Spacer(),
        Center(
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: const Color(0xFFFFFFFF),
              border: Border.all(color: colors.outlineVariant),
              borderRadius: BorderRadius.circular(20),
            ),
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: SizedBox.square(
                dimension: 208,
                child: QrImageView(
                  data: text,
                  size: 208,
                  padding: EdgeInsets.zero,
                ),
              ),
            ),
          ),
        ),
        Text.rich(
          TextSpan(
            children: [
              if (invitation.pin.isNotEmpty) ...[
                const TextSpan(text: "No camera? Enter "),
                TextSpan(
                  text: invitation.pin.split("").join(" "),
                  style: TextStyle(
                    fontWeight: FontWeight.w600,
                    letterSpacing: 1.2,
                    color: colors.onSurface,
                  ),
                ),
                const TextSpan(text: "\n"),
              ],
              TextSpan(
                text:
                    "Works until "
                    "${TimeOfDay.fromDateTime(until).format(context)}",
              ),
            ],
          ),
          textAlign: TextAlign.center,
          style: muted,
        ),
        Center(
          child: TextButton.icon(
            onPressed: () {
              inviteCopied(Caffeine.of(context), text);
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(
                  content: Text("Copied. The clipboard clears in ten minutes."),
                ),
              );
            },
            icon: const Icon(Icons.copy_outlined, size: 18),
            label: const Text("Copy invite"),
          ),
        ),
        const Spacer(),
      ],
    );
  }
}
