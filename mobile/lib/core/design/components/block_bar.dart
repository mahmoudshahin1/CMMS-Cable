import 'package:flutter/material.dart';

/// A solid block: flat front, lit top, shaded side. Only the front face
/// carries the value, so the depth never changes what a bar says.
class _BlockPainter extends CustomPainter {
  final Color color;
  final double depth;

  /// +1 leans to the right, -1 to the left (right-to-left rows).
  final double lean;

  /// Off when another block stands on this one.
  final bool lid;
  const _BlockPainter({required this.color, required this.depth, this.lean = 1, this.lid = true});

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, h = size.height;
    if (w <= 0 || h <= 0) return;
    final dx = depth * lean;
    final edge = lean > 0 ? w : 0.0;
    void face(List<Offset> points, Color c) =>
        canvas.drawPath(Path()..addPolygon(points, true), Paint()..color = c);
    face([Offset(edge, 0), Offset(edge + dx, -depth), Offset(edge + dx, h - depth), Offset(edge, h)],
        Color.lerp(color, Colors.black, 0.28)!);
    canvas.drawRect(Offset.zero & size, Paint()..color = color);
    if (lid) {
      face([Offset.zero, Offset(dx, -depth), Offset(w + dx, -depth), Offset(w, 0)], Color.lerp(color, Colors.white, 0.36)!);
    }
  }

  @override
  bool shouldRepaint(_BlockPainter old) =>
      old.color != color || old.depth != depth || old.lean != lean || old.lid != lid;
}

/// One part of an upright column.
class BlockColumn extends StatelessWidget {
  final double height;
  final double depth;
  final Color color;
  final bool lid;
  const BlockColumn({super.key, required this.height, required this.depth, required this.color, this.lid = true});

  @override
  Widget build(BuildContext context) => CustomPaint(
        painter: _BlockPainter(color: color, depth: depth, lid: lid),
        child: SizedBox(height: height, width: double.infinity),
      );
}

/// One row of a ranking; [share] is the part of the biggest row, 0 to 1.
class BlockBar extends StatelessWidget {
  final double share;
  final Color color;
  final double thickness;
  const BlockBar({super.key, required this.share, required this.color, this.thickness = 11});

  static const double _depth = 5;

  @override
  Widget build(BuildContext context) {
    final rtl = Directionality.of(context) == TextDirection.rtl;
    return Padding(
      padding: const EdgeInsetsDirectional.only(top: _depth, end: _depth),
      child: Align(
        alignment: AlignmentDirectional.centerStart,
        child: TweenAnimationBuilder<double>(
          tween: Tween(begin: 0, end: share.clamp(0.0, 1.0)),
          duration: MediaQuery.disableAnimationsOf(context) ? Duration.zero : const Duration(milliseconds: 450),
          curve: Curves.easeOutCubic,
          builder: (_, value, _) => FractionallySizedBox(
            widthFactor: share <= 0 ? 0 : value.clamp(0.012, 1.0),
            child: CustomPaint(
              painter: _BlockPainter(color: color, depth: _depth, lean: rtl ? -1 : 1),
              child: SizedBox(height: thickness),
            ),
          ),
        ),
      ),
    );
  }
}
