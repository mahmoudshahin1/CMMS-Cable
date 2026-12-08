import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../core/design/cmms_colors.dart';
import '../../../../core/design/components/components.dart';
import '../../../../core/design/tokens.dart';
import '../../../../core/localization/app_strings.dart';
import '../../../../core/scope/department_scope_cubit.dart';
import '../../../../core/scope/department_scope_toggle.dart';
import '../../../auth/presentation/cubit/auth_cubit.dart';
import '../../../auth/presentation/cubit/auth_state.dart';
import '../cubit/analytics_cubit.dart';
import '../cubit/analytics_state.dart';
import '../widgets/downtime_pareto_card.dart';
import '../widgets/sections/analytics_department_comparison_list.dart';
import '../widgets/sections/analytics_department_filter_chips.dart';
import '../widgets/sections/analytics_oee_header.dart';
import '../widgets/sections/analytics_oee_pillars_section.dart';
import '../widgets/sections/analytics_production_kpi_ribbon.dart';
import '../widgets/sections/analytics_reliability_kpi_section.dart';

/// Plant-manager & supervisor OEE analytics screen.
///
/// Uses [AnalyticsOeeHeader] (`ScreenHeader.hero` with Support + Settings +
/// inline open-forms pill), removes the old negative-translate dead space, and
/// renders dedicated [LoadingView], [ErrorView], and [EmptyView] states.
class PlantAnalyticsScreen extends StatelessWidget {
  const PlantAnalyticsScreen({super.key});

  Future<void> _reload(BuildContext context) async {
    final cubit = context.read<AnalyticsCubit>();
    cubit.computeAnalytics();
    await cubit.reloadProcessLogs();
  }

  @override
  Widget build(BuildContext context) {
    final colors = CmmsColors.of(context);

    return Scaffold(
      backgroundColor: colors.bg,
      body: BlocBuilder<AnalyticsCubit, AnalyticsState>(
        builder: (context, state) {
          if (state is AnalyticsLoading) {
            return const Column(
              children: [
                AnalyticsOeeHeader(data: null, selectedDept: null),
                Expanded(child: LoadingView(itemCount: 4)),
              ],
            );
          }

          if (state is! AnalyticsLoaded) {
            return Column(
              children: [
                const AnalyticsOeeHeader(data: null, selectedDept: null),
                Expanded(
                  child: ErrorView(
                    message: context.tr('computing_kpis'),
                    onRetry: () => _reload(context),
                  ),
                ),
              ],
            );
          }

          final data = state.data;
          final authState = context.watch<AuthCubit>().state;
          final currentUser =
              authState is Authenticated ? authState.user : null;
          final scope = DepartmentScopeCubit.maybeOf(context);
          final lockedToDept = DepartmentScopeCubit.evalLockedToOwnDept(
            currentUser,
            showOther: scope?.state ?? false,
          );
          final effectiveSelectedDept =
              (lockedToDept && currentUser?.department != null)
                  ? currentUser!.department
                  : state.selectedDepartment;
          if (lockedToDept &&
              currentUser?.department != null &&
              state.selectedDepartment != currentUser!.department) {
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (context.mounted) {
                context
                    .read<AnalyticsCubit>()
                    .selectDepartment(currentUser.department);
              }
            });
          }
          final selectedDept = effectiveSelectedDept;
          final visibleDeptKpis = (lockedToDept && currentUser?.department != null)
              ? {
                  if (data.departmentKpis.containsKey(currentUser!.department!))
                    currentUser.department!:
                        data.departmentKpis[currentUser.department!]!,
                }
              : data.departmentKpis;
          final isEmpty =
              data.departmentKpis.isEmpty && data.runningMachinesCount == 0;

          return Column(
            children: [
              AnalyticsOeeHeader(data: data, selectedDept: selectedDept),
              Expanded(
                child: RefreshIndicator(
                  onRefresh: () => _reload(context),
                  child: isEmpty
                      ? ListView(
                          physics: const AlwaysScrollableScrollPhysics(),
                          padding: const EdgeInsets.all(AppSpace.md),
                          children: [
                            const DepartmentScopeToggle(),
                            AnalyticsDepartmentFilterChips(
                              selectedDept: selectedDept,
                            ),
                            const SizedBox(height: AppSpace.lg),
                            EmptyView(
                              icon: Icons.bar_chart_rounded,
                              title: context.isArabic
                                  ? 'لا توجد بيانات تحليلات بعد'
                                  : 'No analytics data yet',
                              subtitle: context.isArabic
                                  ? 'اسحب للتحديث أو اختر قسماً آخر'
                                  : 'Pull to refresh or choose another department',
                            ),
                          ],
                        )
                      : ListView(
                          physics: const AlwaysScrollableScrollPhysics(),
                          padding: const EdgeInsets.fromLTRB(
                            AppSpace.md,
                            AppSpace.md,
                            AppSpace.md,
                            AppSpace.xl,
                          ),
                          children: [
                            const DepartmentScopeToggle(),
                            AnalyticsDepartmentFilterChips(
                              selectedDept: selectedDept,
                            ),
                            const SizedBox(height: AppSpace.md),
                            AnalyticsOeePillarsSection(data: data),
                            const SizedBox(height: AppSpace.md),
                            AnalyticsReliabilityKpiSection(data: data),
                            const SizedBox(height: AppSpace.md),
                            DowntimeParetoCard(
                              categoryMinutes: data.downtimeCategoryMinutes,
                              isBaseline: data.downtimeIsBaseline,
                            ),
                            const SizedBox(height: AppSpace.md),
                            AnalyticsDepartmentComparisonList(
                              departmentKpis: visibleDeptKpis,
                            ),
                            const SizedBox(height: AppSpace.lg),
                            SectionHeader(
                              title: context.tr('an_production_summary'),
                            ),
                            const SizedBox(height: AppSpace.sm),
                            AnalyticsProductionKpiRibbon(data: data),
                          ],
                        ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}
