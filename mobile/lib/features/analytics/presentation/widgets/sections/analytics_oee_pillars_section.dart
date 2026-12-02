import 'package:flutter/material.dart';

import '../../../../../core/localization/app_strings.dart';
import '../../../../../core/theme/app_colors.dart';
import '../../../../../core/theme/c_palette.dart';
import '../../../../../core/widgets/c_kit.dart';
import '../../../domain/oee_calculator.dart';
import '../analytics_progress_bar.dart';

/// White card with the three OEE pillars as horizontal progress bars:
/// availability (green), performance (sky) and quality (blue).
class AnalyticsOeePillarsSection extends StatelessWidget {
  final PlantAnalyticsData data;

  const AnalyticsOeePillarsSection({
    super.key,
    required this.data,
  });

  Widget _row(
    BuildContext context, {
    required String label,
    required double percentage,
    required Color color,
  }) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  label,
                  style: TextStyle(
                    color: cTitleColor(context),
                    fontSize: 13.5,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              Text(
                '${percentage.toStringAsFixed(0)}%',
                style: TextStyle(
                  color: cTitleColor(context),
                  fontSize: 12.5,
                  fontWeight: FontWeight.w900,
                ),
              ),
            ],
          ),
          const SizedBox(height: 7),
          AnalyticsProgressBar(fraction: percentage / 100, color: color),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final designBased = data.performanceBasis != PerformanceBasis.actual;
    final noteColor = designBased ? CPalette.assigned : CPalette.done;

    return CCard(
      radius: 24,
      padding: const EdgeInsets.fromLTRB(18, 18, 18, 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _row(
            context,
            label: context.tr('availability_title'),
            percentage: data.availability,
            color: CPalette.done,
          ),
          _row(
            context,
            label: context.tr('performance_title'),
            percentage: data.performance,
            color: CPalette.sky,
          ),
          _row(
            context,
            label: context.tr('quality_title'),
            percentage: data.quality,
            color: context.isDarkMode ? CPalette.medium : CPalette.blue,
          ),
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Row(
              children: [
                Icon(
                  designBased
                      ? Icons.info_outline_rounded
                      : Icons.check_circle_outline_rounded,
                  size: 15,
                  color: noteColor,
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    designBased
                        ? context.tr('an_performance_note_design')
                        : context.tr('an_performance_note_actual'),
                    style: TextStyle(
                      color: cMutedColor(context),
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
