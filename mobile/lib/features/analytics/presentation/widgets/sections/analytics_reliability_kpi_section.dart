import 'package:flutter/material.dart';

import '../../../../../core/localization/app_strings.dart';
import '../../../../../core/theme/c_palette.dart';
import '../../../../../core/widgets/c_kit.dart';
import '../../../domain/oee_calculator.dart';

/// Three stat tiles: MTTR, MTBF and scrap rate.
class AnalyticsReliabilityKpiSection extends StatelessWidget {
  final PlantAnalyticsData data;

  const AnalyticsReliabilityKpiSection({
    super.key,
    required this.data,
  });

  @override
  Widget build(BuildContext context) {
    final scrapPct = (100.0 - data.quality).clamp(0.0, 100.0);
    final tiles = <Widget>[
      Expanded(
        child: CStatTile(
          value: context.trArgs('an_min_short', {
            'val': data.mttrMinutes.toStringAsFixed(0),
          }),
          label: 'MTTR',
          valueColor: cTitleColor(context),
        ),
      ),
      const SizedBox(width: 10),
      Expanded(
        child: CStatTile(
          value: context.trArgs('an_hour_short', {
            'val': data.mtbfHours.toStringAsFixed(0),
          }),
          label: 'MTBF',
          valueColor: cTitleColor(context),
        ),
      ),
      const SizedBox(width: 10),
      Expanded(
        child: CStatTile(
          value: '${scrapPct.toStringAsFixed(1)}%',
          label: data.scrapIsEstimated
              ? context.tr('an_scrap_est')
              : context.tr('an_scrap'),
          valueColor: CPalette.high,
        ),
      ),
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(children: tiles),
        if (data.reliabilityIsBaseline) ...[
          const SizedBox(height: 8),
          Text(
            context.tr('an_reliability_baseline'),
            style: TextStyle(color: cMutedColor(context), fontSize: 11),
          ),
        ],
      ],
    );
  }
}
