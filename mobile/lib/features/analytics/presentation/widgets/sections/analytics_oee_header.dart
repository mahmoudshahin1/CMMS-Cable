import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../../core/localization/app_strings.dart';
import '../../../../../core/widgets/c_brand_header.dart';
import '../../../../assets/domain/enums/department_type.dart';
import '../../../../auth/presentation/screens/settings_screen.dart';
import '../../../domain/oee_calculator.dart';
import '../../cubit/analytics_cubit.dart';
import 'analytics_department_filter_chips.dart';

/// Concept C analytics header: title + actions, the big overall OEE figure
/// with a status line, and the department filter chips.
class AnalyticsOeeHeader extends StatelessWidget {
  final PlantAnalyticsData data;
  final DepartmentType? selectedDept;

  const AnalyticsOeeHeader({
    super.key,
    required this.data,
    required this.selectedDept,
  });

  String _statusText(BuildContext context) {
    final oee = data.overallOee;
    if (oee >= 85.0) return context.tr('oee_world_class');
    if (oee >= 70.0) return context.tr('oee_acceptable');
    return context.tr('oee_attention');
  }

  String _basisText(BuildContext context) {
    switch (data.performanceBasis) {
      case PerformanceBasis.actual:
        return context.tr('an_basis_actual');
      case PerformanceBasis.mixed:
        return context.trArgs('an_basis_mixed', {
          'actual': '${data.machinesWithActualSpeed}',
          'total': '${data.runningMachinesCount}',
        });
      case PerformanceBasis.design:
        return context.tr('an_basis_design');
    }
  }

  @override
  Widget build(BuildContext context) {
    final topInset = MediaQuery.of(context).padding.top;
    return CBrandHeader(
      padding: EdgeInsets.fromLTRB(18, topInset + 14, 18, 56),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  context.tr('an_title'),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 21,
                    fontWeight: FontWeight.w900,
                  ),
                ),
              ),
              IconButton(
                icon: const Icon(Icons.refresh_rounded, color: Colors.white),
                tooltip: context.tr('recalculate_tooltip'),
                onPressed: () {
                  final cubit = context.read<AnalyticsCubit>();
                  cubit.computeAnalytics();
                  cubit.reloadProcessLogs();
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      content: Text(context.tr('oee_updated_snack')),
                      duration: const Duration(seconds: 1),
                    ),
                  );
                },
              ),
              IconButton(
                icon: const Icon(Icons.settings_rounded, color: Colors.white),
                tooltip: context.tr('settings_title'),
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute(builder: (_) => const SettingsScreen()),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Text(
                '${data.overallOee.toStringAsFixed(0)}%',
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 58,
                  height: 1.0,
                  fontWeight: FontWeight.w900,
                ),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      context.tr('an_overall_oee'),
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 15,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      _statusText(context),
                      style: TextStyle(
                        color: Colors.white.withValues(alpha: 0.85),
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      _basisText(context),
                      style: TextStyle(
                        color: Colors.white.withValues(alpha: 0.7),
                        fontSize: 11,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          AnalyticsDepartmentFilterChips(selectedDept: selectedDept),
        ],
      ),
    );
  }
}
