import 'package:flutter/material.dart';
import '../../../../../core/design/cmms_colors.dart';

import '../../../../../core/localization/app_strings.dart';
import '../../../../../core/widgets/kpi_metric_card.dart';
import '../../../domain/oee_calculator.dart';

/// Horizontal scroll ribbon showing top metrics: Production Output, Total
/// Downtime, Scrap, and Parts Cost.
class AnalyticsProductionKpiRibbon extends StatelessWidget {
  final PlantAnalyticsData data;

  const AnalyticsProductionKpiRibbon({
    super.key,
    required this.data,
  });

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
      child: Row(
        children: [
          KpiMetricCard(
            title: context.tr('an_prod_output'),
            value: '${data.totalProductionKm.toStringAsFixed(1)}k',
            subtitle: context.tr('prod_output_sub'),
            icon: Icons.straighten_rounded,
            accentColor: CmmsColors.of(context).brand,
          ),
          const SizedBox(width: 10),
          KpiMetricCard(
            title: context.tr('an_total_downtime'),
            value: '${data.totalDowntimeHours.toStringAsFixed(1)}h',
            subtitle: context.tr('downtime_hours_sub'),
            icon: Icons.timer_outlined,
            accentColor: CmmsColors.of(context).danger,
          ),
          const SizedBox(width: 10),
          KpiMetricCard(
            title: context.tr('an_scrap_rate'),
            value: '${data.totalScrapKm.toStringAsFixed(2)}k',
            subtitle: context.tr('scrap_km_sub'),
            icon: Icons.delete_sweep_rounded,
            accentColor: CmmsColors.of(context).accent,
          ),
          const SizedBox(width: 10),
          KpiMetricCard(
            title: context.tr('an_parts_cost'),
            value: '\$${data.totalMaintenanceCost.toStringAsFixed(0)}',
            subtitle: context.tr('parts_cost_sub'),
            icon: Icons.attach_money_rounded,
            accentColor: CmmsColors.of(context).success,
          ),
        ],
      ),
    );
  }
}
