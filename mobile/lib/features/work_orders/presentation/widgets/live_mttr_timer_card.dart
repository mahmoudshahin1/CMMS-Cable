import 'package:flutter/material.dart';
import '../../../../core/localization/app_strings.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/c_palette.dart';
import 'wo_visuals.dart';

/// Stat tile showing the live elapsed repair time (MTTR) while a repair is in
/// progress (blue timer on the Concept C detail screen).
class LiveMttrTimerCard extends StatelessWidget {
  final String formattedTimer;

  const LiveMttrTimerCard({super.key, required this.formattedTimer});

  @override
  Widget build(BuildContext context) {
    return WoMetricTile(
      label: context.tr('cwo_repair_timer'),
      value: formattedTimer,
      valueColor: context.isDarkMode ? CPalette.sky : CPalette.blue,
    );
  }
}
