import "dart:math";

import "package:flutter/widgets.dart";

class ScreenBody extends StatelessWidget {
  const ScreenBody({required this.children, this.spacing = 0, super.key});

  final List<Widget> children;
  final double spacing;

  /// The widest the content grows; wider windows centre it.
  static const double maxWidth = 600;

  @override
  Widget build(BuildContext context) => SafeArea(
    child: LayoutBuilder(
      builder: (context, constraints) {
        final side = max<double>(24, (constraints.maxWidth - maxWidth) / 2);
        return CustomScrollView(
          slivers: [
            SliverFillRemaining(
              hasScrollBody: false,
              child: Padding(
                padding: EdgeInsets.fromLTRB(side, 8, side, 32),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  spacing: spacing,
                  children: children,
                ),
              ),
            ),
          ],
        );
      },
    ),
  );
}
