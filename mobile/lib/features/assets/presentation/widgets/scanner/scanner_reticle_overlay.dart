import 'package:flutter/material.dart';

import '../../../../../core/design/app_typography.dart';
import '../../../../../core/design/cmms_colors.dart';
import '../../../../../core/design/tokens.dart';
import '../../../../../core/localization/app_strings.dart';

/// Scanner viewfinder: four rounded corner brackets and a sweeping scan line.
class ScannerReticleOverlay extends StatelessWidget {
  final AnimationController laserController;

  const ScannerReticleOverlay({
    super.key,
    required this.laserController,
  });

  @override
  Widget build(BuildContext context) {
    final reticleColor = CmmsColors.dark.brand;
    return IgnorePointer(
      child: LayoutBuilder(
        builder: (context, constraints) {
          final w = constraints.maxWidth;
          final h = constraints.maxHeight;
          final frame = Rect.fromLTRB(w * 0.145, h * 0.09, w * 0.855, h * 0.91);
          const laserInset = 26.0;

          return Stack(
            children: [
              Positioned.fromRect(
                rect: frame,
                child: CustomPaint(
                  painter: _BracketPainter(color: reticleColor),
                ),
              ),
              AnimatedBuilder(
                animation: laserController,
                builder: (context, _) {
                  final travel = frame.height - 44;
                  return Positioned(
                    top: frame.top + 22 + travel * laserController.value,
                    left: frame.left + laserInset,
                    width: frame.width - laserInset * 2,
                    child: Container(
                      height: 3,
                      decoration: BoxDecoration(
                        color: reticleColor,
                        borderRadius: BorderRadius.circular(2),
                        boxShadow: [
                          BoxShadow(
                            color: reticleColor.withValues(alpha: 0.65),
                            blurRadius: 10,
                            spreadRadius: 1,
                          ),
                        ],
                      ),
                    ),
                  );
                },
              ),
              Positioned(
                left: 0,
                right: 0,
                bottom: h * 0.025,
                child: Center(
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: AppSpace.sm + 4,
                      vertical: AppSpace.xs,
                    ),
                    decoration: BoxDecoration(
                      color: Colors.black.withValues(alpha: 0.55),
                      borderRadius: AppRadius.mdAll,
                    ),
                    child: Text(
                      context.tr('point_camera_at_barcode'),
                      style: AppText.caption(context)
                          .copyWith(color: Colors.white),
                    ),
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _BracketPainter extends CustomPainter {
  final Color color;
  const _BracketPainter({required this.color});

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 4
      ..strokeCap = StrokeCap.round;

    final arm = (size.shortestSide * 0.16).clamp(22.0, 44.0);
    const r = 14.0;
    final w = size.width;
    final h = size.height;

    Path corner(double x, double y, double dx, double dy) {
      return Path()
        ..moveTo(x, y + dy * arm)
        ..lineTo(x, y + dy * r)
        ..quadraticBezierTo(x, y, x + dx * r, y)
        ..lineTo(x + dx * arm, y);
    }

    canvas.drawPath(corner(0, 0, 1, 1), paint);
    canvas.drawPath(corner(w, 0, -1, 1), paint);
    canvas.drawPath(corner(0, h, 1, -1), paint);
    canvas.drawPath(corner(w, h, -1, -1), paint);
  }

  @override
  bool shouldRepaint(covariant _BracketPainter oldDelegate) =>
      oldDelegate.color != color;
}
