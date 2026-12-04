import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../../core/design/app_typography.dart';
import '../../../../../core/design/components/components.dart';
import '../../../../../core/design/tokens.dart';
import '../../../../../core/localization/app_strings.dart';
import '../../../../assets/domain/enums/department_type.dart';
import '../../../../auth/presentation/screens/settings_screen.dart';
import '../../../../support/presentation/screens/support_screen.dart';
import '../../../../work_orders/presentation/widgets/global_open_forms_strip.dart';
import '../../../domain/oee_calculator.dart';
import '../../cubit/analytics_cubit.dart';

/// Hero header for Plant Manager / Supervisor Analytics.
///
/// Includes Refresh, Support (fixing the missing manager entry point),
/// Settings, the headline OEE readout, and the inline scoped open-forms pill.
class AnalyticsOeeHeader extends StatelessWidget {
  final PlantAnalyticsData? data;
  final DepartmentType? selectedDept;

  const AnalyticsOeeHeader({
    super.key,
    required this.data,
    required this.selectedDept,
  });

  String _statusText(BuildContext context, PlantAnalyticsData d) {
    final oee = d.overallOee;
    if (oee >= 85.0) return context.tr('oee_world_class');
    if (oee >= 70.0) return context.tr('oee_acceptable');
    return context.tr('oee_attention');
  }

  String _basisText(BuildContext context, PlantAnalyticsData d) {
    switch (d.performanceBasis) {
      case PerformanceBasis.actual:
        return context.tr('an_basis_actual');
      case PerformanceBasis.mixed:
        return context.trArgs('an_basis_mixed', {
          'actual': '${d.machinesWithActualSpeed}',
          'total': '${d.runningMachinesCount}',
        });
      case PerformanceBasis.design:
        return context.tr('an_basis_design');
    }
  }

  @override
  Widget build(BuildContext context) {
    final d = data;
    return ScreenHeader.hero(
      title: context.tr('an_title'),
      subtitle: selectedDept == null
          ? context.tr('all_depts_filter')
          : selectedDept!.localizedName(context.isArabic),
      actions: [
        Semantics(
          button: true,
          label: context.tr('recalculate_tooltip'),
          child: IconButton(
            icon: const Icon(
              Icons.refresh_rounded,
              color: Colors.white,
              size: AppIconSize.md,
            ),
            tooltip: context.tr('recalculate_tooltip'),
            constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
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
        ),
        Semantics(
          button: true,
          label: context.tr('support_title'),
          child: IconButton(
            key: const Key('home_support_btn'),
            icon: const Icon(
              Icons.headset_mic_rounded,
              color: Colors.white,
              size: AppIconSize.md,
            ),
            tooltip: context.tr('support_title'),
            constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute(builder: (_) => const SupportScreen()),
            ),
          ),
        ),
        Semantics(
          button: true,
          label: context.tr('c_settings_title'),
          child: IconButton(
            key: const Key('home_settings_btn'),
            icon: const Icon(
              Icons.settings_rounded,
              color: Colors.white,
              size: AppIconSize.md,
            ),
            tooltip: context.tr('c_settings_title'),
            constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute(builder: (_) => const SettingsScreen()),
            ),
          ),
        ),
      ],
      bottom: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          if (d != null) ...[
            Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Text(
                  '${d.overallOee.toStringAsFixed(0)}%',
                  style: AppText.display(context).copyWith(
                    color: Colors.white,
                    fontSize: 44,
                    height: 1.05,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
                const SizedBox(width: AppSpace.md),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        context.tr('an_overall_oee'),
                        style: AppText.heading(context).copyWith(
                          color: Colors.white,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        _statusText(context, d),
                        style: AppText.caption(context).copyWith(
                          color: Colors.white.withValues(alpha: 0.88),
                        ),
                      ),
                      Text(
                        _basisText(context, d),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: AppText.caption(context).copyWith(
                          color: Colors.white.withValues(alpha: 0.72),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: AppSpace.sm),
          ],
          const Align(
            alignment: AlignmentDirectional.centerStart,
            child: GlobalOpenFormsStrip(compact: true, onDarkHeader: true),
          ),
        ],
      ),
    );
  }
}
