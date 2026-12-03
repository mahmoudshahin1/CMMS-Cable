import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../core/localization/app_strings.dart';
import '../../../../core/widgets/c_kit.dart';
import '../cubit/analytics_cubit.dart';
import '../cubit/analytics_state.dart';
import '../widgets/downtime_pareto_card.dart';
import '../widgets/sections/analytics_department_comparison_list.dart';
import '../widgets/sections/analytics_oee_header.dart';
import '../widgets/sections/analytics_oee_pillars_section.dart';
import '../widgets/sections/analytics_production_kpi_ribbon.dart';
import '../widgets/sections/analytics_reliability_kpi_section.dart';

/// Concept C analytics screen: gradient header with the overall OEE, a card
/// of the three OEE pillars, MTTR / MTBF / scrap tiles, downtime reasons, a
/// department comparison and a production summary ribbon.
class PlantAnalyticsScreen extends StatelessWidget {
  const PlantAnalyticsScreen({super.key});

  /// How far the first card overlaps the gradient header.
  static const double _headerOverlap = 34;

  static const EdgeInsets _gutter = EdgeInsets.symmetric(horizontal: 16);

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: BlocBuilder<AnalyticsCubit, AnalyticsState>(
        builder: (context, state) {
          if (state is AnalyticsLoading) {
            return const Center(child: CircularProgressIndicator());
          }

          if (state is! AnalyticsLoaded) {
            return Center(child: Text(context.tr('computing_kpis')));
          }

          final data = state.data;
          final selectedDept = state.selectedDepartment;

          return RefreshIndicator(
            onRefresh: () async {
              final cubit = context.read<AnalyticsCubit>();
              cubit.computeAnalytics();
              await cubit.reloadProcessLogs();
            },
            child: SingleChildScrollView(
              physics: const AlwaysScrollableScrollPhysics(),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  AnalyticsOeeHeader(data: data, selectedDept: selectedDept),
                  // The body is lifted so the first card overlaps the header.
                  Transform.translate(
                    offset: const Offset(0, -_headerOverlap),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Padding(
                          padding: _gutter,
                          child: AnalyticsOeePillarsSection(data: data),
                        ),
                        const SizedBox(height: 14),
                        Padding(
                          padding: _gutter,
                          child: AnalyticsReliabilityKpiSection(data: data),
                        ),
                        const SizedBox(height: 14),
                        Padding(
                          padding: _gutter,
                          child: DowntimeParetoCard(
                            categoryMinutes: data.downtimeCategoryMinutes,
                            isBaseline: data.downtimeIsBaseline,
                          ),
                        ),
                        const SizedBox(height: 14),
                        Padding(
                          padding: _gutter,
                          child: AnalyticsDepartmentComparisonList(
                            departmentKpis: data.departmentKpis,
                          ),
                        ),
                        const SizedBox(height: 18),
                        Padding(
                          padding: _gutter,
                          child: CSectionTitle(
                            context.tr('an_production_summary'),
                          ),
                        ),
                        const SizedBox(height: 6),
                        AnalyticsProductionKpiRibbon(data: data),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}
