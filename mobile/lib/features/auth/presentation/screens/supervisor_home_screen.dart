import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../core/design/cmms_colors.dart';
import '../../../../core/design/components/components.dart';
import '../../../../core/design/status_styles.dart';
import '../../../../core/design/tokens.dart';
import '../../../../core/localization/app_strings.dart';
import '../../../../core/scope/department_scope_cubit.dart';
import '../../../../core/scope/department_scope_toggle.dart';
import '../../../analytics/presentation/cubit/analytics_cubit.dart';
import '../../../analytics/presentation/cubit/analytics_state.dart';
import '../../../analytics/presentation/screens/plant_analytics_screen.dart';
import '../../../assets/domain/enums/machine_status.dart';
import '../../../assets/domain/models/machine_model.dart';
import '../../../assets/presentation/cubit/machine_cubit.dart';
import '../../../assets/presentation/cubit/machine_state.dart';
import '../../../assets/presentation/screens/machine_detail_screen.dart';
import '../../../work_orders/domain/enums/work_order_status.dart';
import '../../../work_orders/domain/models/work_order_model.dart';
import '../../../work_orders/presentation/cubit/work_order_cubit.dart';
import '../../../work_orders/presentation/cubit/work_order_state.dart';
import '../../../work_orders/presentation/screens/work_order_detail_screen.dart';
import '../../../work_orders/presentation/screens/work_orders_list_screen.dart';
import '../cubit/auth_cubit.dart';
import '../cubit/auth_state.dart';
import '../widgets/home/home_kit.dart';
import '../widgets/home/repeat_failure_alert_card.dart';

/// Home dashboard for maintenance engineers and production engineers.
///
/// Layout hierarchy:
/// 1. Hero greeting header with inline scoped open-forms pill, support, settings.
/// 2. Three tappable KPI [StatTile]s with chevrons (stopped assets sheet,
///    under-repair → WO list, OEE → Analytics tab).
/// 3. Repeat-failure alert card (when applicable).
/// 4. "Waiting for review" [RecordRow]s each with a real "Review" button.
/// 5. Shift summary footer (active technicians + average response time).
class SupervisorHomeScreen extends StatelessWidget {
  static const int _maxRows = 5;

  const SupervisorHomeScreen({super.key});

  Future<void> _refresh(BuildContext context) async {
    await Future.wait([
      context.read<MachineCubit>().loadMachines(silent: true),
      context.read<WorkOrderCubit>().loadWorkOrders(silent: true),
    ]);
    if (context.mounted) context.read<AnalyticsCubit>().computeAnalytics();
  }

  void _showDownMachinesSheet(
    BuildContext context,
    List<MachineModel> downMachines,
  ) {
    showAppSheet<void>(
      context,
      title:
          '${context.tr('home_stat_assets_downtime')} (${downMachines.length})',
      body: (sheetCtx) {
        final brightness = Theme.of(sheetCtx).brightness;
        if (downMachines.isEmpty) {
          return EmptyView(
            icon: Icons.check_circle_outline_rounded,
            title: sheetCtx.tr('home_assets_downtime_empty'),
          );
        }
        return Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (var i = 0; i < downMachines.length; i++) ...[
              if (i > 0) const SizedBox(height: AppSpace.sm),
              Builder(
                builder: (_) {
                  final m = downMachines[i];
                  final style = MachineStatusStyle.of(
                    m.status,
                    brightness: brightness,
                  );
                  return RecordRow(
                    code: m.code,
                    title: m.name.isNotEmpty ? m.name : m.code,
                    accentColor: style.fg,
                    badges: [
                      StatusChip.fromStyle(
                        style,
                        label: homeMachineStatusLabel(sheetCtx, m.status),
                        compact: true,
                      ),
                    ],
                    onTap: () {
                      Navigator.of(sheetCtx).pop();
                      Navigator.of(context).push(
                        MaterialPageRoute(
                          builder: (_) =>
                              MachineDetailScreen(machineCode: m.code),
                        ),
                      );
                    },
                  );
                },
              ),
            ],
          ],
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = CmmsColors.of(context);
    final brightness = Theme.of(context).brightness;
    final authState = context.watch<AuthCubit>().state;
    final user = authState is Authenticated ? authState.user : null;
    final scope = DepartmentScopeCubit.maybeOf(context);
    final lockToOwn = DepartmentScopeCubit.evalLockedToOwnDept(
      user,
      showOther: scope?.state ?? false,
    );
    final dept = lockToOwn ? user?.department : null;

    final machineState = context.watch<MachineCubit>().state;
    final woState = context.watch<WorkOrderCubit>().state;
    final analyticsState = context.watch<AnalyticsCubit>().state;

    final machinesLoaded = machineState is MachineLoaded;
    final List<MachineModel> machines = machineState is MachineLoaded
        ? machineState.allMachines
            .where((m) => !lockToOwn || (user != null && user.ownsDepartment(m.department)))
            .toList()
        : const [];
    final machineIds = machines.map((m) => m.id).toSet();
    final machineById = {for (final m in machines) m.id: m};

    final woLoaded = woState is WorkOrderLoaded;
    final List<WorkOrderModel> orders = woState is WorkOrderLoaded
        ? woState.allWorkOrders
            .where((w) => !lockToOwn || machineIds.contains(w.machineId))
            .toList()
        : const [];

    final downMachines = machines
        .where(
          (m) =>
              m.status == MachineStatus.downtimeMaintenance ||
              m.status == MachineStatus.underRepair,
        )
        .toList();
    final underRepair =
        machines.where((m) => m.status == MachineStatus.underRepair).length;

    String oeeText = '—';
    if (analyticsState is AnalyticsLoaded) {
      final deptKpi =
          dept == null ? null : analyticsState.data.departmentKpis[dept];
      final oee = deptKpi?.oee ?? analyticsState.data.overallOee;
      oeeText = '${oee.round()}%';
    }

    final pending = orders
        .where(
          (w) =>
              w.status == WorkOrderStatus.completed ||
              w.status == WorkOrderStatus.verified,
        )
        .toList()
      ..sort((a, b) => b.createdAt.compareTo(a.createdAt));

    final activeTechs = orders
        .where((w) => w.status.isActive && w.assignedToTechnicianId != null)
        .map((w) => w.assignedToTechnicianId)
        .toSet()
        .length;

    final responseMinutes = orders
        .where((w) => w.startedAt != null)
        .map((w) {
          final m = w.startedAt!.difference(w.createdAt).inSeconds / 60.0;
          return m < 0 ? 0.0 : m;
        })
        .toList();
    final avgResponse = responseMinutes.isEmpty
        ? null
        : responseMinutes.reduce((a, b) => a + b) / responseMinutes.length;

    String num(int n) => machinesLoaded ? '$n' : '—';

    return HomeScaffold(
      header: HomeHeader(user: user),
      onRefresh: () => _refresh(context),
      children: [
        const DepartmentScopeToggle(),
        // 1. All three KPI tiles tappable with chevrons (equal height)
        IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                child: StatTile(
                  key: const Key('sup_assets_downtime_tile'),
                  value: num(downMachines.length),
                  label: context.tr('home_stat_assets_downtime'),
                  icon: Icons.warning_amber_rounded,
                  tone: colors.danger,
                  onTap: () => _showDownMachinesSheet(context, downMachines),
                ),
              ),
              const SizedBox(width: AppSpace.sm),
              Expanded(
                child: StatTile(
                  key: const Key('sup_under_repair_tile'),
                  value: num(underRepair),
                  label: context.tr('home_stat_under_repair'),
                  icon: Icons.build_circle_outlined,
                  tone: WoStatusStyle.of(
                    WorkOrderStatus.inProgress,
                    brightness: brightness,
                  ).fg,
                  onTap: () => homeGoToTab(
                    context,
                    2,
                    () => const WorkOrdersListScreen(),
                  ),
                ),
              ),
              const SizedBox(width: AppSpace.sm),
              Expanded(
                child: StatTile(
                  key: const Key('sup_oee_tile'),
                  value: oeeText,
                  label: context.tr('home_stat_oee'),
                  icon: Icons.speed_rounded,
                  tone: colors.brand,
                  onTap: () => homeGoToTab(
                    context,
                    3,
                    () => const PlantAnalyticsScreen(),
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: AppSpace.md),

        // 2. Repeat-failure alert card (keeps key 'repeat_failure_alert_card')
        const RepeatFailureAlertCard(),

        // 3. "Waiting for review" section with real Review buttons
        SectionHeader(
          title: context.isArabic ? 'بانتظار المراجعة' : 'Waiting for review',
          count: pending.length,
          actionLabel: pending.isNotEmpty
              ? (context.isArabic ? 'عرض الكل' : 'View all')
              : null,
          onAction: pending.isNotEmpty
              ? () => homeGoToTab(
                    context,
                    2,
                    () => const WorkOrdersListScreen(),
                  )
              : null,
        ),
        const SizedBox(height: AppSpace.xs),
        if (!woLoaded)
          const LoadingView(itemCount: 2)
        else if (pending.isEmpty)
          AppCard(
            padding: EdgeInsets.zero,
            child: EmptyView(
              compact: true,
              icon: Icons.verified_outlined,
              title: context.tr('home_no_pending'),
            ),
          )
        else ...[
          for (var i = 0; i < pending.take(_maxRows).length; i++) ...[
            if (i > 0) const SizedBox(height: AppSpace.sm),
            Builder(
              builder: (_) {
                final wo = pending[i];
                final m = machineById[wo.machineId];
                final mCode = m?.code ?? wo.machineId;
                final prioStyle = PriorityStyle.of(
                  wo.priority,
                  brightness: brightness,
                );
                return RecordRow(
                  code: '${homeWoCode(wo)} · $mCode',
                  title: wo.title,
                  accentColor: prioStyle.fg,
                  badges: [
                    StatusChip.workOrder(context, wo.status, compact: true),
                    if (DepartmentScopeCubit.evalOtherDept(
                      user,
                      m?.department,
                      showOther: scope?.state ?? false,
                    ))
                      const OtherDeptBadge(),
                  ],
                  trailing: AppButton.tonal(
                    label: context.isArabic ? 'مراجعة' : 'Review',
                    onPressed: () => Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (_) => WorkOrderDetailScreen(workOrder: wo),
                      ),
                    ),
                  ),
                  onTap: () => Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (_) => WorkOrderDetailScreen(workOrder: wo),
                    ),
                  ),
                );
              },
            ),
          ],
        ],
        const SizedBox(height: AppSpace.md),

        // 4. Compact shift summary metrics
        AppCard(
          padding: const EdgeInsets.all(AppSpace.md),
          child: Column(
            children: [
              KeyValueRow(
                icon: Icons.engineering_outlined,
                label: context.isArabic ? 'الفنيون النشطون' : 'Active technicians',
                value: woLoaded ? '$activeTechs' : '—',
                showDivider: true,
              ),
              KeyValueRow(
                icon: Icons.timer_outlined,
                label: context.isArabic ? 'متوسط الاستجابة' : 'Avg response',
                value: avgResponse == null
                    ? '—'
                    : homeFormatMinutes(context, avgResponse),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
