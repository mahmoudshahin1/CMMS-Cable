import 'package:flutter/material.dart';
import '../../../../core/design/cmms_colors.dart';

import '../../../../core/localization/app_strings.dart';
import '../../../../core/widgets/c_kit.dart';
import '../../../downtime/domain/enums/downtime_category.dart';
import 'analytics_progress_bar.dart';

/// Downtime reasons card: one colored horizontal bar per category with its
/// minutes, longest first (top 5).
class DowntimeParetoCard extends StatelessWidget {
  final Map<DowntimeCategory, int> categoryMinutes;

  /// True when the minutes are a placeholder baseline (no downtime logged).
  final bool isBaseline;

  const DowntimeParetoCard({
    super.key,
    required this.categoryMinutes,
    this.isBaseline = false,
  });

  static Color colorFor(DowntimeCategory category) {
    switch (category) {
      case DowntimeCategory.mechanicalBreakdown:
        return CmmsColors.light.danger;
      case DowntimeCategory.electricalBreakdown:
        return CmmsColors.light.accent;
      case DowntimeCategory.processSetup:
        return CmmsColors.light.warning;
      case DowntimeCategory.processQualityHold:
        return const Color(0xFF06B6D4);
      case DowntimeCategory.processMaterialShortage:
        return CmmsColors.light.info;
      case DowntimeCategory.utilityFailure:
        return const Color(0xFF6D28D9);
      case DowntimeCategory.plannedMaintenance:
        return CmmsColors.light.success;
    }
  }

  @override
  Widget build(BuildContext context) {
    final sorted = categoryMinutes.entries.where((e) => e.value > 0).toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    final top = sorted.take(5).toList();
    final maxMinutes = top.isEmpty ? 1 : top.first.value;

    return CCard(
      radius: 24,
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          CSectionTitle(context.tr('an_downtime_reasons')),
          const SizedBox(height: 14),
          for (final entry in top)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Row(
                children: [
                  SizedBox(
                    width: 96,
                    child: Text(
                      entry.key.localizedName(context.isArabic),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: cTitleColor(context),
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: AnalyticsProgressBar(
                      fraction: entry.value / maxMinutes,
                      color: colorFor(entry.key),
                    ),
                  ),
                  const SizedBox(width: 10),
                  SizedBox(
                    width: 44,
                    child: Text(
                      context.trArgs('an_min_short', {'val': '${entry.value}'}),
                      textAlign: TextAlign.end,
                      style: TextStyle(
                        color: cMutedColor(context),
                        fontSize: 11.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          if (isBaseline)
            Text(
              context.tr('an_downtime_baseline'),
              style: TextStyle(color: cMutedColor(context), fontSize: 11),
            ),
        ],
      ),
    );
  }
}
