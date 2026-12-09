import "package:island/app/name.dart";
import "package:material_ui/material_ui.dart";

class IslandMark extends StatelessWidget {
  const IslandMark({this.scale = 2, super.key});

  final int scale;

  static const _width = 14;
  static const _height = 13;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Semantics(
      label: appName,
      child: CustomPaint(
        size: Size((_width * scale).toDouble(), (_height * scale).toDouble()),
        painter: _Mark(land: colors.onSurface, sea: colors.primary),
      ),
    );
  }
}

class _Mark extends CustomPainter {
  const _Mark({required this.land, required this.sea});

  final Color land;
  final Color sea;

  static const _fronds = [
    (3, 0, 3, 1),
    (8, 0, 3, 1),
    (1, 1, 2, 1),
    (6, 1, 3, 1),
    (11, 1, 2, 1),
    (0, 2, 1, 1),
    (5, 2, 2, 1),
    (8, 2, 1, 1),
    (13, 2, 1, 1),
    (0, 3, 1, 1),
    (6, 3, 1, 1),
    (13, 3, 1, 1),
  ];

  static const _land = [
    (7, 2, 1, 1),
    (7, 3, 1, 1),
    (7, 4, 1, 1),
    (7, 5, 1, 1),
    (6, 6, 1, 1),
    (6, 7, 1, 1),
    (6, 8, 1, 1),
    (2, 9, 10, 1),
    (1, 10, 12, 1),
  ];

  static const _sea = [
    (0, 12, 2, 1),
    (4, 12, 2, 1),
    (8, 12, 2, 1),
    (12, 12, 2, 1),
  ];

  @override
  void paint(Canvas canvas, Size size) {
    final cell = size.width / IslandMark._width;
    void fill(List<(int, int, int, int)> cells, Color color) {
      final paint = Paint()
        ..color = color
        ..isAntiAlias = false;
      for (final (x, y, w, h) in cells) {
        canvas.drawRect(
          Rect.fromLTWH(x * cell, y * cell, w * cell, h * cell),
          paint,
        );
      }
    }

    fill(_fronds, sea);
    fill(_land, land);
    fill(_sea, sea);
  }

  @override
  bool shouldRepaint(_Mark oldDelegate) =>
      oldDelegate.land != land || oldDelegate.sea != sea;
}
