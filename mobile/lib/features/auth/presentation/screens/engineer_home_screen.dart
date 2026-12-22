import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../core/departments/department_catalog.dart';
import '../../../../core/design/app_typography.dart';
import '../../../../core/design/cmms_colors.dart';
import '../../../../core/design/components/components.dart';
import '../../../../core/design/tokens.dart';
import '../../../../core/localization/app_strings.dart';
import '../../../analytics/presentation/screens/plant_analytics_screen.dart';
import '../../../facility_requests/data/facility_repository.dart';
import '../../../facility_requests/presentation/screens/facility_request_screen.dart';
import '../../../machine_reports/presentation/screens/internal_stop_screen.dart';
import '../../../machine_reports/presentation/screens/machine_month_report_screen.dart';
import '../../../assets/domain/enums/machine_status.dart';
import '../../../assets/domain/models/machine_model.dart';
import '../../../assets/presentation/cubit/machine_cubit.dart';
import '../../../assets/presentation/cubit/machine_state.dart';
import '../../../assets/presentation/screens/machine_detail_screen.dart';
import '../../../work_orders/domain/enums/work_order_status.dart';
import '../../../work_orders/domain/enums/work_order_type.dart';
import '../../../work_orders/presentation/cubit/work_order_cubit.dart';
import '../../../work_orders/presentation/cubit/work_order_state.dart';
import '../../../work_orders/presentation/screens/work_orders_list_screen.dart';
import '../cubit/auth_cubit.dart';
import '../cubit/auth_state.dart';
import '../widgets/home/home_kit.dart';

/// Home for production and maintenance engineers: one card per department
/// they hold, showing running vs stopped machines. Tap a department to see
/// its machines, tap a machine for hours / breakdown history.
class EngineerHomeScreen extends StatelessWidget {
  const EngineerHomeScreen({super.key});

  Future<void> _refresh(BuildContext context) async {
    await Future.wait([
      context.read<MachineCubit>().loadMachines(silent: true),
      context.read<WorkOrderCubit>().loadWorkOrders(silent: true),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    final colors = CmmsColors.of(context);
    final isAr = context.isArabic;
    final user = (context.watch<AuthCubit>().state is Authenticated)
        ? (context.watch<AuthCubit>().state as Authenticated).user
        : null;
    final machineState = context.watch<MachineCubit>().state;
    final woState = context.watch<WorkOrderCubit>().state;

    final loaded = machineState is MachineLoaded;
    final machines = loaded
        ? machineState.allMachines
            .where((m) => user == null || user.allDepartmentCodes.isEmpty || user.ownsDepartmentCode(m.effectiveDepartmentCode))
            .toList()
        : <MachineModel>[];

    // Group by department code, keeping the user's own department order.
    final order = <String>[...?user?.allDepartmentCodes];
    final groups = <String, List<MachineModel>>{};
    for (final m in machines) {
      groups.putIfAbsent(m.effectiveDepartmentCode, () => []).add(m);
    }
    final codes = [
      ...order.where(groups.containsKey),
      ...groups.keys.where((c) => !order.contains(c)),
    ];

    bool isRunning(MachineModel m) => m.status == MachineStatus.running;
    final ids = machines.map((m) => m.id).toSet();
    final openBreakdowns = woState is WorkOrderLoaded
        ? woState.allWorkOrders
            .where((w) =>
                ids.contains(w.machineId) &&
                w.type == WorkOrderType.breakdown &&
                w.status.isActive)
            .length
        : null;
    final waitingReview = woState is WorkOrderLoaded
        ? woState.allWorkOrders
            .where((w) =>
                ids.contains(w.machineId) &&
                (w.status == WorkOrderStatus.completed ||
                    w.status == WorkOrderStatus.verified))
            .length
        : null;
    final stopped = machines.where((m) => !isRunning(m)).length;

    return HomeScaffold(
      header: HomeHeader(user: user),
      onRefresh: () => _refresh(context),
      children: [
        Row(children: [
          Expanded(
            child: StatTile(
              value: loaded ? '${machines.length - stopped}' : '—',
              label: isAr ? 'شغالة' : 'Running',
              icon: Icons.check_circle_rounded,
              tone: colors.success,
            ),
          ),
          const SizedBox(width: AppSpace.xs),
          Expanded(
            child: StatTile(
              value: loaded ? '$stopped' : '—',
              label: isAr ? 'واقفة' : 'Stopped',
              icon: Icons.warning_amber_rounded,
              tone: colors.danger,
            ),
          ),
          const SizedBox(width: AppSpace.xs),
          Expanded(
            child: StatTile(
              value: openBreakdowns?.toString() ?? '—',
              label: isAr ? 'أعطال مفتوحة' : 'Open breakdowns',
              icon: Icons.build_circle_outlined,
              tone: colors.warning,
              onTap: () => homeGoToTab(context, 2, () => const WorkOrdersListScreen()),
            ),
          ),
        ]),
        const SizedBox(height: AppSpace.sm),
        SectionHeader(title: isAr ? 'الأقسام' : 'Departments'),
        const SizedBox(height: AppSpace.xs),
        if (!loaded)
          const LoadingView(itemCount: 2)
        else if (codes.isEmpty)
          AppCard(
            child: EmptyView(
              compact: true,
              icon: Icons.factory_outlined,
              title: isAr ? 'مفيش أقسام متسجلة عليك' : 'No departments assigned',
            ),
          )
        else
          for (final c in codes) ...[
            _DeptCard(
              code: c,
              machines: groups[c]!,
              onTap: () => Navigator.of(context).push(MaterialPageRoute(
                  builder: (_) => DepartmentMachinesScreen(
                      deptCode: c, machines: groups[c]!))),
            ),
            const SizedBox(height: AppSpace.xs),
          ],
        const SizedBox(height: AppSpace.xs),
        SectionHeader(title: isAr ? 'تقارير وطلبات' : 'Reports and requests'),
        const SizedBox(height: AppSpace.xs),
        HomeShortcutRow(items: [
          HomeShortcut(
            key: const Key('engineer_month_report_btn'),
            icon: Icons.bar_chart_rounded,
            label: isAr ? 'تقرير الشهر' : 'Month report',
            tone: colors.success,
            onTap: () => _push(context, const MachineMonthReportScreen()),
          ),
          HomeShortcut(
            key: const Key('engineer_review_btn'),
            icon: Icons.fact_check_outlined,
            label: isAr ? 'للمراجعة' : 'To review',
            badge: waitingReview,
            onTap: () =>
                homeGoToTab(context, 2, () => const WorkOrdersListScreen()),
          ),
          HomeShortcut(
            key: const Key('engineer_internal_stop_btn'),
            icon: Icons.timer_outlined,
            label: isAr ? 'توقف داخلي' : 'Internal stop',
            tone: colors.warning,
            onTap: () => _push(context, const InternalStopScreen()),
          ),
          HomeShortcut(
            icon: Icons.insights_rounded,
            label: isAr ? 'تحليلات' : 'Analytics',
            onTap: () =>
                homeGoToTab(context, 3, () => const PlantAnalyticsScreen()),
          ),
          HomeShortcut(
            key: const Key('home_forklift_btn'),
            icon: Icons.local_shipping_rounded,
            label: isAr ? 'فورك ليفت' : 'Forklift',
            onTap: () => _push(context,
                const FacilityRequestScreen(kind: FacilityKind.forklift)),
          ),
          HomeShortcut(
            key: const Key('home_ac_btn'),
            icon: Icons.ac_unit_rounded,
            label: isAr ? 'تكييف' : 'AC',
            tone: colors.info,
            onTap: () =>
                _push(context, const FacilityRequestScreen(kind: FacilityKind.ac)),
          ),
        ]),
      ],
    );
  }

  void _push(BuildContext context, Widget screen) =>
      Navigator.of(context).push(MaterialPageRoute(builder: (_) => screen));
}

class _DeptCard extends StatelessWidget {
  final String code;
  final List<MachineModel> machines;
  final VoidCallback onTap;
  const _DeptCard({required this.code, required this.machines, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final colors = CmmsColors.of(context);
    final isAr = context.isArabic;
    final running = machines.where((m) => m.status == MachineStatus.running).length;
    final stopped = machines.length - running;
    Widget count(int n, String label, Color c) => Text.rich(
          TextSpan(children: [
            TextSpan(
              text: '$n ',
              style: AppText.heading(context, color: c),
            ),
            TextSpan(
              text: label,
              style: AppText.caption(context, color: colors.inkMuted),
            ),
          ]),
        );
    return AppCard(
      key: Key('dept_card_$code'),
      onTap: onTap,
      padding: const EdgeInsets.symmetric(
          horizontal: AppSpace.sm, vertical: AppSpace.xs + 2),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(children: [
            Expanded(
              child: Text(
                DepartmentCatalog.labelFor(code, isArabic: isAr),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AppText.heading(context).copyWith(fontSize: 15),
              ),
            ),
            count(running, isAr ? 'شغالة' : 'running', colors.success),
            const SizedBox(width: AppSpace.sm),
            count(stopped, isAr ? 'واقفة' : 'stopped',
                stopped > 0 ? colors.danger : colors.inkMuted),
            const SizedBox(width: AppSpace.xxs),
            Icon(Icons.chevron_right_rounded,
                size: AppIconSize.md, color: colors.inkMuted),
          ]),
          const SizedBox(height: AppSpace.xs),
          // Green share = running machines, the rest = stopped.
          AnimatedShareBar(
            value: machines.isEmpty ? 0 : running / machines.length,
            color: colors.success,
            background: colors.danger.withValues(alpha: stopped > 0 ? 0.55 : 0.1),
          ),
        ],
      ),
    );
  }
}

/// Machines of one department: green running, red stopped.
class DepartmentMachinesScreen extends StatelessWidget {
  final String deptCode;
  final List<MachineModel> machines;
  const DepartmentMachinesScreen({super.key, required this.deptCode, required this.machines});

  @override
  Widget build(BuildContext context) {
    final colors = CmmsColors.of(context);
    final isAr = context.isArabic;
    final sorted = [...machines]..sort((a, b) => a.code.compareTo(b.code));
    return Scaffold(
      backgroundColor: colors.bg,
      body: Column(children: [
        ScreenHeader.compact(
            title: DepartmentCatalog.labelFor(deptCode, isArabic: isAr)),
        Expanded(
          child: ListView.separated(
            padding: const EdgeInsets.all(AppSpace.sm),
            itemCount: sorted.length,
            separatorBuilder: (_, __) => const SizedBox(height: AppSpace.xs),
            itemBuilder: (_, i) {
              final m = sorted[i];
              final ok = m.status == MachineStatus.running;
              final tone = ok ? colors.success : colors.danger;
              return RecordRow(
                code: m.code,
                title: m.name.isNotEmpty ? m.name : m.code,
                accentColor: tone,
                badges: [
                  StatusChip(
                    label: ok ? (isAr ? 'شغالة' : 'Running') : (isAr ? 'واقفة' : 'Stopped'),
                    fg: tone,
                    bg: tone.withValues(alpha: 0.12),
                    icon: ok ? Icons.check_circle_rounded : Icons.warning_amber_rounded,
                    compact: true,
                  ),
                ],
                onTap: () => Navigator.of(context).push(MaterialPageRoute(
                    builder: (_) => MachineDetailScreen(machineCode: m.code))),
              );
            },
          ),
        ),
      ]),
    );
  }
}
