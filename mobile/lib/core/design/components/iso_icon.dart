import 'package:flutter/material.dart';

import '../iso_icons.g.dart';

export '../iso_icons.g.dart' show IsoIcons;

/// One of the app's own solid icons, lit like the plant map. [tone] colours its
/// main part. Small ones leave their floor out so the thing itself stays big.
class IsoIcon extends StatelessWidget {
  final IsoIcons icon;
  final Color tone;
  final double size;
  final bool? floor;
  const IsoIcon(this.icon, {super.key, this.tone = const Color(0xFF1D63C4), this.size = 44, this.floor});

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
        child: RepaintBoundary(
          child: CustomPaint(
            size: Size.square(size),
            painter: _IsoPainter(icon, tone, floor ?? size >= 56, Theme.of(context).brightness == Brightness.dark),
          ),
        ),
      );
}

class _IsoPainter extends CustomPainter {
  final IsoIcons icon;
  final Color tone;
  final bool floor;
  final bool dark;
  const _IsoPainter(this.icon, this.tone, this.floor, this.dark);

  /// [light] is how much light a side gets, 0 to 12.
  Color _of(String material, int light) {
    final d = light / 12;
    if (material == 'w') return Color.lerp(Colors.white, const Color(0xFFB9C7DA), (1 - d) * 0.45)!;
    final base = switch (material) {
      's' => const Color(0xFF9FB0C6),
      'k' => dark ? const Color(0xFF52688F) : const Color(0xFF23395D),
      'f' => dark ? const Color(0xFF33445F) : const Color(0xFFDFE7F1),
      'c' => const Color(0xFFD98A4E),
      _ => tone,
    };
    return d >= 0.5
        ? Color.lerp(base, Colors.white, (d - 0.5) * 1.05)!
        : Color.lerp(base, const Color(0xFF04122B), (0.5 - d) * 0.82)!;
  }

  @override
  void paint(Canvas canvas, Size size) {
    final (x, y, side) = floor ? (0.0, 0.0, 100.0) : isoBox[icon]!;
    canvas
      ..scale(size.width / side)
      ..translate(-x, -y);
    // Without its floor the thing gets a soft shadow, so it stands instead of floating.
    if (!floor) {
      canvas.drawOval(
        Rect.fromCenter(center: Offset(x + side / 2, y + side * 0.86), width: side * 0.88, height: side * 0.3),
        Paint()..color = const Color(0xFF0B2A5B).withValues(alpha: dark ? 0.35 : 0.13),
      );
    }
    for (final (material, shade, points) in isoFaces[icon]!) {
      if (material == 'f' && !floor) continue;
      final path = Path()..moveTo(points[0], points[1]);
      for (var i = 2; i < points.length; i += 2) {
        path.lineTo(points[i], points[i + 1]);
      }
      path.close();
      final color = _of(material, shade);
      canvas
        ..drawPath(path, Paint()..color = color)
        // Hides the hairline between two faces of the same thing.
        ..drawPath(
          path,
          Paint()
            ..color = color
            ..style = PaintingStyle.stroke
            ..strokeWidth = 0.5
            ..strokeJoin = StrokeJoin.round,
        );
    }
  }

  @override
  bool shouldRepaint(_IsoPainter old) => old.icon != icon || old.tone != tone || old.floor != floor || old.dark != dark;
}
