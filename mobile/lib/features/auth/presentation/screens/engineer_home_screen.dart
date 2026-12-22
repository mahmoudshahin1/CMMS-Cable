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
          const SizedBox(width: AppSpace.sm),
          Expanded(
            child: StatTile(
              value: loaded ? '$stopped' : '—',
              label: isAr ? 'واقفة' : 'Stopped',
              icon: Icons.warning_amber_rounded,
              tone: colors.danger,
            ),
          ),
          const SizedBox(width: AppSpace.sm),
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
        const SizedBox(height: AppSpace.lg),
        Text(isAr ? 'الأقسام' : 'Departments', style: AppText.title(context)),
        const SizedBox(height: AppSpace.sm),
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
            const SizedBox(height: AppSpace.sm),
          ],
        const SizedBox(height: AppSpace.md),
        Text(isAr ? 'تقارير' : 'Reports', style: AppText.title(context)),
        const SizedBox(height: AppSpace.sm),
        AppButton.primary(
          key: const Key('engineer_month_report_btn'),
          label: isAr ? 'تقرير تشغيل الماكينات (الشهر)' : 'Machine uptime report (month)',
          icon: Icons.bar_chart_rounded,
          expanded: true,
          onPressed: () => Navigator.of(context).push(
              MaterialPageRoute(builder: (_) => const MachineMonthReportScreen())),
        ),
        const SizedBox(height: AppSpace.sm),
        AppButton.tonal(
          label: isAr ? 'تحليلات المصنع' : 'Plant analytics',
          icon: Icons.insights_rounded,
          expanded: true,
          onPressed: () => homeGoToTab(context, 3, () => const PlantAnalyticsScreen()),
        ),
        const SizedBox(height: AppSpace.sm),
        AppButton.tonal(
          key: const Key('engineer_internal_stop_btn'),
          label: isAr ? 'تسجيل توقف داخلي' : 'Log internal stop',
          icon: Icons.timer_outlined,
          expanded: true,
          onPressed: () => Navigator.of(context).push(
              MaterialPageRoute(builder: (_) => const InternalStopScreen())),
        ),
        const SizedBox(height: AppSpace.sm),
        Row(children: [
          Expanded(
            child: AppButton.tonal(
              key: const Key('home_forklift_btn'),
              label: isAr ? 'فورك ليفت' : 'Forklift',
              icon: Icons.local_shipping_rounded,
              expanded: true,
              onPressed: () => Navigator.of(context).push(MaterialPageRoute(
                  builder: (_) => const FacilityRequestScreen(kind: FacilityKind.forklift))),
            ),
          ),
          const SizedBox(width: AppSpace.sm),
          Expanded(
            child: AppButton.tonal(
              key: const Key('home_ac_btn'),
              label: isAr ? 'تكييف' : 'AC',
              icon: Icons.ac_unit_rounded,
              expanded: true,
              onPressed: () => Navigator.of(context).push(MaterialPageRoute(
                  builder: (_) => const FacilityRequestScreen(kind: FacilityKind.ac))),
            ),
          ),
        ]),
        const SizedBox(height: AppSpace.sm),
        AppButton.tonal(
          label: isAr
              ? 'بانتظار المراجعة${waitingReview == null ? '' : ' ($waitingReview)'}'
              : 'Waiting for review${waitingReview == null ? '' : ' ($waitingReview)'}',
          icon: Icons.fact_check_outlined,
          expanded: true,
          onPressed: () => homeGoToTab(context, 2, () => const WorkOrdersListScreen()),
        ),
      ],
    );
  }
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
    return InkWell(
      key: Key('dept_card_$code'),
      borderRadius: BorderRadius.circular(18),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.all(AppSpace.md),
        decoration: BoxDecoration(
          color: colors.surface,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: colors.border),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(children: [
              Expanded(
                child: Text(DepartmentCatalog.labelFor(code, isArabic: isAr),
                    style: AppText.heading(context)),
              ),
              Icon(Icons.chevron_right_rounded, color: colors.inkMuted),
            ]),
            const SizedBox(height: AppSpace.sm),
            Row(children: [
              _pill(context, colors.success, Icons.check_circle_rounded,
                  '$running ${isAr ? 'شغالة' : 'running'}'),
              const SizedBox(width: AppSpace.sm),
              _pill(context, stopped > 0 ? colors.danger : colors.inkMuted,
                  Icons.warning_amber_rounded,
                  '$stopped ${isAr ? 'واقفة' : 'stopped'}'),
            ]),
          ],
        ),
      ),
    );
  }

  Widget _pill(BuildContext context, Color c, IconData i, String t) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: BoxDecoration(
            color: c.withValues(alpha: 0.12),
            borderRadius: BorderRadius.circular(20)),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Icon(i, size: 18, color: c),
          const SizedBox(width: 6),
          Text(t, style: AppText.label(context, color: c)),
        ]),
      );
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
            padding: const EdgeInsets.all(AppSpace.md),
            itemCount: sorted.length,
            separatorBuilder: (_, __) => const SizedBox(height: AppSpace.sm),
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
