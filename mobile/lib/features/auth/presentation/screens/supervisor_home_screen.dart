import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../core/localization/app_strings.dart';
import '../../../../core/theme/c_palette.dart';
import '../../../../core/widgets/c_kit.dart';
import '../../../analytics/presentation/cubit/analytics_cubit.dart';
import '../../../analytics/presentation/cubit/analytics_state.dart';
import '../../../analytics/presentation/screens/plant_analytics_screen.dart';
import '../../../assets/domain/enums/machine_status.dart';
import '../../../assets/domain/models/machine_model.dart';
import '../../../assets/presentation/cubit/machine_cubit.dart';
import '../../../assets/presentation/cubit/machine_state.dart';
import '../../../assets/presentation/screens/plant_overview_screen.dart';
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

/// Concept C home dashboard for maintenance / production supervisors.
///
/// Real data: stopped / under-repair machines from [MachineCubit], OEE from
/// [AnalyticsCubit] and the work orders awaiting verification from
/// [WorkOrderCubit]. Supervisors that belong to a department only see that
/// department's machines and orders (same scoping as the work orders list).
class SupervisorHomeScreen extends StatelessWidget {
  /// Maximum number of pending-verification rows shown.
  static const int _maxRows = 3;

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
    showCSheet<void>(
      context: context,
      builder: (ctx) => Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          CSectionTitle(
            ctx.tr('home_stat_assets_downtime'),
            trailing: CStatusPill(
              label: '${downMachines.length}',
              color: CPalette.critical,
            ),
          ),
          const SizedBox(height: 12),
          if (downMachines.isEmpty)
            Text(
              ctx.tr('home_assets_downtime_empty'),
              style: TextStyle(color: cMutedColor(ctx), fontSize: 13.5),
            )
          else
            for (final m in downMachines)
              Container(
                margin: const EdgeInsets.only(bottom: 8),
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: cFieldColor(ctx),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            m.name,
                            style: TextStyle(
                              color: cTitleColor(ctx),
                              fontSize: 14,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          Text(
                            m.code,
                            textDirection: TextDirection.ltr,
                            style: TextStyle(
                              color: cMutedColor(ctx),
                              fontSize: 12,
                            ),
                          ),
                        ],
                      ),
                    ),
                    CStatusPill(
                      label: homeMachineStatusLabel(ctx, m.status),
                      color: homeMachineStatusColor(m.status),
                    ),
                  ],
                ),
              ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final authState = context.watch<AuthCubit>().state;
    final user = authState is Authenticated ? authState.user : null;
    final dept = user?.department;

    final machineState = context.watch<MachineCubit>().state;
    final woState = context.watch<WorkOrderCubit>().state;
    final analyticsState = context.watch<AnalyticsCubit>().state;

    final machinesLoaded = machineState is MachineLoaded;
    final List<MachineModel> machines = machineState is MachineLoaded
        ? machineState.allMachines
            .where((m) => dept == null || m.department == dept)
            .toList()
        : const [];
    final machineIds = machines.map((m) => m.id).toSet();

    final woLoaded = woState is WorkOrderLoaded;
    final List<WorkOrderModel> orders = woState is WorkOrderLoaded
        ? woState.allWorkOrders
            .where((w) => dept == null || machineIds.contains(w.machineId))
            .toList()
        : const [];

    final downMachines = machines
        .where((m) =>
            m.status == MachineStatus.downtimeMaintenance ||
            m.status == MachineStatus.underRepair)
        .toList();
    final underRepair =
        machines.where((m) => m.status == MachineStatus.underRepair).length;

    String oeeText = '—';
    if (analyticsState is AnalyticsLoaded) {
      final deptKpi = dept == null
          ? null
          : analyticsState.data.departmentKpis[dept];
      final oee = deptKpi?.oee ?? analyticsState.data.overallOee;
      oeeText = '${oee.round()}%';
    }

    // Orders waiting for a supervisor decision: test-run confirmation
    // (completed) and final approval (verified).
    final pending = orders
        .where((w) =>
            w.status == WorkOrderStatus.completed ||
            w.status == WorkOrderStatus.verified)
        .toList()
      ..sort((a, b) => b.createdAt.compareTo(a.createdAt));

    final activeTechs = orders
        .where((w) => w.status.isActive && w.assignedToTechnicianId != null)
        .map((w) => w.assignedToTechnicianId)
        .toSet()
        .length;

    // Average response = time between a report being raised and repair start.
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
        Row(
          children: [
            Expanded(
              child: GestureDetector(
                key: const Key('sup_assets_downtime_tile'),
                onTap: () => _showDownMachinesSheet(context, downMachines),
                child: CStatTile(
                  value: num(downMachines.length),
                  label: context.tr('home_stat_assets_downtime'),
                  valueColor: CPalette.critical,
                ),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: CStatTile(
                value: num(underRepair),
                label: context.tr('home_stat_under_repair'),
                valueColor: CPalette.fixing,
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: CStatTile(
                value: oeeText,
                label: context.tr('home_stat_oee'),
                valueColor: CPalette.blue,
              ),
            ),
          ],
        ),
        const SizedBox(height: 14),
        const RepeatFailureAlertCard(),
        CCard(
          padding: const EdgeInsets.fromLTRB(18, 16, 18, 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              CSectionTitle(
                context.tr('home_pending_verification'),
                trailing: pending.isEmpty
                    ? null
                    : CStatusPill(
                        label: context.trArgs('home_n_requests', {
                          'n': '${pending.length}',
                        }),
                        color: CPalette.assigned,
                      ),
              ),
              const SizedBox(height: 10),
              if (!woLoaded)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 18),
                  child: Center(
                    child: SizedBox(
                      width: 22,
                      height: 22,
                      child: CircularProgressIndicator(strokeWidth: 2.4),
                    ),
                  ),
                )
              else if (pending.isEmpty)
                HomeEmptyHint(
                  icon: Icons.verified_outlined,
                  text: context.tr('home_no_pending'),
                )
              else
                for (final wo in pending.take(_maxRows))
                  _PendingRow(workOrder: wo),
              const SizedBox(height: 6),
              Divider(color: cMutedColor(context).withValues(alpha: 0.25)),
              const SizedBox(height: 4),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      context.trArgs('home_active_techs', {
                        'n': woLoaded ? '$activeTechs' : '—',
                      }),
                      style: _footerStyle(context),
                    ),
                  ),
                  Text(
                    context.trArgs('home_avg_response', {
                      't': avgResponse == null
                          ? '—'
                          : homeFormatMinutes(context, avgResponse),
                    }),
                    style: _footerStyle(context),
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        HomeShortcutRow(
          items: [
            HomeShortcut(
              icon: Icons.factory_rounded,
              label: context.tr('home_shortcut_factory'),
              // Supervisor tabs: 0 Home, 1 Factory, 2 Work orders, 3 Analytics.
              onTap: () =>
                  homeGoToTab(context, 1, () => const PlantOverviewScreen()),
            ),
            HomeShortcut(
              icon: Icons.build_rounded,
              label: context.tr('home_shortcut_orders'),
              onTap: () =>
                  homeGoToTab(context, 2, () => const WorkOrdersListScreen()),
            ),
            HomeShortcut(
              icon: Icons.bar_chart_rounded,
              label: context.tr('home_shortcut_analytics'),
              onTap: () =>
                  homeGoToTab(context, 3, () => const PlantAnalyticsScreen()),
            ),
          ],
        ),
      ],
    );
  }

  static TextStyle _footerStyle(BuildContext context) => TextStyle(
        color: cMutedColor(context),
        fontSize: 12,
        fontWeight: FontWeight.w700,
      );
}

class _PendingRow extends StatelessWidget {
  final WorkOrderModel workOrder;

  const _PendingRow({required this.workOrder});

  @override
  Widget build(BuildContext context) {
    return InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: () => Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => WorkOrderDetailScreen(workOrder: workOrder),
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Row(
          children: [
            Expanded(
              child: Text(
                '${homeWoCode(workOrder)} · ${workOrder.title}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: cTitleColor(context),
                  fontSize: 13.5,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
            const SizedBox(width: 10),
            CStatusPill(
              label: context.tr('home_verify'),
              color: CPalette.done,
            ),
          ],
        ),
      ),
    );
  }
}
