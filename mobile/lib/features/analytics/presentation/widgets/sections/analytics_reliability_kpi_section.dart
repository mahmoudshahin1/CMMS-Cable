import 'package:flutter/material.dart';

import '../../../../../core/design/app_typography.dart';
import '../../../../../core/design/cmms_colors.dart';
import '../../../../../core/design/components/components.dart';
import '../../../../../core/design/tokens.dart';
import '../../../../../core/localization/app_strings.dart';
import '../../../domain/oee_calculator.dart';

/// Three equal-height reliability stat tiles: MTTR, MTBF, and scrap rate.
class AnalyticsReliabilityKpiSection extends StatelessWidget {
  final PlantAnalyticsData data;

  const AnalyticsReliabilityKpiSection({
    super.key,
    required this.data,
  });

  @override
  Widget build(BuildContext context) {
    final colors = CmmsColors.of(context);
    final scrapPct = (100.0 - data.quality).clamp(0.0, 100.0);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                child: StatTile(
                  value: context.trArgs('an_min_short', {
                    'val': data.mttrMinutes.toStringAsFixed(0),
                  }),
                  label: 'MTTR',
                  icon: Icons.build_circle_outlined,
                  tone: colors.brand,
                ),
              ),
              const SizedBox(width: AppSpace.sm),
              Expanded(
                child: StatTile(
                  value: context.trArgs('an_hour_short', {
                    'val': data.mtbfHours.toStringAsFixed(0),
                  }),
                  label: 'MTBF',
                  icon: Icons.timeline_rounded,
                  tone: colors.success,
                ),
              ),
              const SizedBox(width: AppSpace.sm),
              Expanded(
                child: StatTile(
                  value: '${scrapPct.toStringAsFixed(1)}%',
                  label: data.scrapIsEstimated
                      ? context.tr('an_scrap_est')
                      : context.tr('an_scrap'),
                  icon: Icons.recycling_rounded,
                  tone: colors.accent,
                ),
              ),
            ],
          ),
        ),
        if (data.reliabilityIsBaseline) ...[
          const SizedBox(height: AppSpace.xs + 2),
          Text(
            context.tr('an_reliability_baseline'),
            style: AppText.caption(context).copyWith(color: colors.inkMuted),
          ),
        ],
      ],
    );
  }
}
