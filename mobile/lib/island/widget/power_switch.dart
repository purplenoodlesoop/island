import "dart:math";

import "package:caffeine/caffeine.dart";
import "package:flutter_caffeine/flutter_caffeine.dart";
import "package:island/app/name.dart";
import "package:island/follow/follower.dart";
import "package:island/island/model/status.dart";
import "package:island/island/store/following.dart";
import "package:material_ui/material_ui.dart";

enum PowerLook { off, busy, on }

extension PowerLookContext on BuildContext {
  PowerLook get powerLook => switch (state(following)) {
    StatusStopped() => PowerLook.off,
    StatusWorking() => PowerLook.busy,
    StatusRunning(:final home, :final seen, :final failure)
        when state(approved) && !home && !seen && failure == null =>
      PowerLook.busy,
    StatusRunning() => PowerLook.on,
  };
}

class PowerSwitch extends StatefulWidget {
  const PowerSwitch({super.key});

  @override
  State<PowerSwitch> createState() => _PowerSwitchState();
}

class _PowerSwitchState extends State<PowerSwitch>
    with SingleTickerProviderStateMixin {
  late final _turn = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 800),
  );

  static const _motion = Duration(milliseconds: 350);
  static const _curve = Curves.easeInOutCubic;

  @override
  void dispose() {
    _turn.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final look = context.powerLook;
    final status = context.state(following);
    final busy = look == PowerLook.busy;
    if (busy && !_turn.isAnimating) {
      _turn.repeat();
    }
    final scope = Caffeine.of(context);
    final tap = switch (status) {
      StatusStopped() => () => followAsked(scope),
      StatusRunning() => () => followStopped(scope),
      StatusWorking() => null,
    };
    return Semantics(
      button: true,
      toggled: look != PowerLook.off,
      label: appName,
      child: GestureDetector(
        onTap: tap,
        child: AnimatedContainer(
          duration: _motion,
          curve: _curve,
          width: 112,
          height: 64,
          decoration: BoxDecoration(
            color: look == PowerLook.on
                ? colors.primary
                : colors.surfaceContainerLowest,
            borderRadius: BorderRadius.circular(32),
            border: Border.all(
              width: 3,
              color: look == PowerLook.off ? colors.outline : colors.primary,
            ),
          ),
          child: Stack(
            children: [
              AnimatedPositioned(
                duration: _motion,
                curve: _curve,
                top: 7,
                left: switch (look) {
                  PowerLook.off => 7,
                  PowerLook.busy => 31,
                  PowerLook.on => 55,
                },
                child: TweenAnimationBuilder<double>(
                  tween: Tween(end: busy ? 1 : 0),
                  duration: _motion,
                  curve: _curve,
                  onEnd: () {
                    if (!busy) {
                      _turn.stop();
                    }
                  },
                  builder: (_, hollow, _) => RotationTransition(
                    turns: _turn,
                    child: TweenAnimationBuilder<Color?>(
                      tween: ColorTween(
                        end: switch (look) {
                          PowerLook.off => colors.onSurfaceVariant,
                          PowerLook.busy => colors.primary,
                          PowerLook.on => colors.surface,
                        },
                      ),
                      duration: _motion,
                      builder: (_, color, _) => CustomPaint(
                        size: const Size.square(44),
                        painter: _Knob(
                          hollow: hollow,
                          color: color ?? colors.onSurfaceVariant,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Knob extends CustomPainter {
  const _Knob({required this.hollow, required this.color});

  final double hollow;
  final Color color;

  static const _ring = 5.0;

  @override
  void paint(Canvas canvas, Size size) {
    final radius = size.width / 2;
    final stroke = radius + (_ring - radius) * hollow;
    final sweep = 2 * pi - pi / 2 * hollow;
    canvas.drawArc(
      Rect.fromCircle(
        center: size.center(Offset.zero),
        radius: radius - stroke / 2,
      ),
      -pi / 2,
      sweep,
      false,
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = stroke,
    );
  }

  @override
  bool shouldRepaint(_Knob old) => old.hollow != hollow || old.color != color;
}
