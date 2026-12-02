import 'package:flutter/material.dart';

import '../../../../core/theme/app_colors.dart';

/// Rounded horizontal bar on a soft track. Fills from the reading-start side
/// (right in Arabic / RTL, left in English).
class AnalyticsProgressBar extends StatelessWidget {
  final double fraction;
  final Color color;
  final double height;

  const AnalyticsProgressBar({
    super.key,
    required this.fraction,
    required this.color,
    this.height = 12,
  });

  @override
  Widget build(BuildContext context) {
    final track = context.isDarkMode
        ? AppColors.slateBorder
        : const Color(0xFFE1E8F2);
    return Container(
      height: height,
      decoration: BoxDecoration(
        color: track,
        borderRadius: BorderRadius.circular(height),
      ),
      child: Align(
        alignment: AlignmentDirectional.centerStart,
        child: FractionallySizedBox(
          widthFactor: fraction.clamp(0.0, 1.0),
          child: Container(
            decoration: BoxDecoration(
              color: color,
              borderRadius: BorderRadius.circular(height),
            ),
          ),
        ),
      ),
    );
  }
}
