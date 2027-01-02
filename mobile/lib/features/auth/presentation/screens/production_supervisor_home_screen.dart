import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../core/design/app_typography.dart';
import '../../../../core/design/cmms_colors.dart';
import '../../../../core/design/components/components.dart';
import '../../../../core/design/status_styles.dart';
import '../../../../core/design/tokens.dart';
import '../../../../core/localization/app_strings.dart';
import '../../../../core/scope/person_scope.dart';
import '../../../assets/domain/models/machine_model.dart';
import '../../../assets/presentation/cubit/machine_cubit.dart';
import '../../../assets/presentation/cubit/machine_state.dart';
import '../../../assets/presentation/screens/machine_detail_screen.dart';
import '../../../work_orders/domain/enums/work_order_status.dart';
import '../../../work_orders/domain/enums/work_order_type.dart';
import '../../../work_orders/presentation/cubit/work_order_cubit.dart';
import '../../../work_orders/presentation/cubit/work_order_state.dart';
import '../../../work_orders/presentation/screens/simple_breakdown_screen.dart';
import '../../domain/models/user_model.dart';
import '../../../assets/presentation/screens/machine_list_screen.dart';
import '../../../work_orders/domain/logic/my_work_filter.dart';
import '../../../work_orders/domain/logic/order_rights.dart';
import '../../../work_orders/domain/models/work_order_model.dart';
import '../cubit/auth_cubit.dart';
import '../cubit/auth_state.dart';
import '../widgets/home/home_kit.dart';
import '../widgets/home/home_sections.dart';

enum _MachineFilter { all, stopped, running }

/// Home for production supervisors: only THEIR machines, one small row each.
/// Green = running, red = stopped. One tap opens the breakdown report.
class ProductionSupervisorHomeScreen extends StatefulWidget {
  const ProductionSupervisorHomeScreen({super.key});

  /// Machines the supervisor is assigned to; falls back to all machines of
  /// their department(s) when no explicit assignment exists.
  static List<MachineModel> myMachines(UserModel? user, List<MachineModel> all) {
    if (user == null) return const [];
    final assigned = user.effectiveAssignedMachineIds
        .where((id) => id.isNotEmpty)
        .toSet();
    return all.where((m) {
      if (!user.canActOnMachine(m)) return false;
      if (assigned.isNotEmpty) return assigned.contains(m.id);
      return user.ownsDepartmentCode(m.effectiveDepartmentCode);
    }).toList()
      ..sort((a, b) => a.code.compareTo(b.code));
  }

  @override
  State<ProductionSupervisorHomeScreen> createState() =>
      _ProductionSupervisorHomeScreenState();
}

class _ProductionSupervisorHomeScreenState
    extends State<ProductionSupervisorHomeScreen> {
  _MachineFilter _filter = _MachineFilter.all;

  Future<void> _refresh() async {
    await Future.wait([
      context.read<MachineCubit>().loadMachines(silent: true),
      context.read<WorkOrderCubit>().loadWorkOrders(silent: true),
    ]);
  }

  void _open(Widget screen) =>
      Navigator.of(context).push(MaterialPageRoute(builder: (_) => screen));

  @override
  Widget build(BuildContext context) {
    final colors = CmmsColors.of(context);
    final isAr = context.isArabic;
    final authState = context.watch<AuthCubit>().state;
    final user = authState is Authenticated ? authState.user : null;
    final machineState = context.watch<MachineCubit>().state;
    final woState = context.watch<WorkOrderCubit>().state;

    final machines = machineState is MachineLoaded
        ? ProductionSupervisorHomeScreen.myMachines(
            user, machineState.allMachines)
        : <MachineModel>[];
    final reported = woState is WorkOrderLoaded
        ? woState.allWorkOrders
            .where((w) =>
                w.type == WorkOrderType.breakdown && w.status.isActive)
            .map((w) => w.machineId)
            .toSet()
        : const <String>{};

    final byId = {
      if (machineState is MachineLoaded)
        for (final m in machineState.allMachines) m.id: m,
    };
    final toConfirm = woState is WorkOrderLoaded && user != null
        ? PersonScope(user: user).orders(
            woState.allWorkOrders.where((w) =>
                w.type == WorkOrderType.breakdown && canConfirmTest(w, user, byId[w.machineId])),
            byId,
            ownOnly: true)
        : const <WorkOrderModel>[];
    final canReport = canCreateOrders(user);

    final running = machines.where(isMachineRunning).length;
    final shown = switch (_filter) {
      _MachineFilter.all => machines,
      _MachineFilter.running => machines.where(isMachineRunning).toList(),
      _MachineFilter.stopped =>
        machines.where((m) => !isMachineRunning(m)).toList(),
    };

    return HomeScaffold(
      header: HomeHeader(user: user),
      onRefresh: _refresh,
      children: [
        HomeWorkOrderList(
          title: isAr ? 'اتصلحت: جرّبها وأكّد' : 'Repaired: try it and confirm',
          orders: toConfirm,
          machineById: byId,
          tab: MyWorkTab.review,
          statuses: const {WorkOrderStatus.completed},
          ownDepartmentsOnly: true,
        ),
        SectionHeader(title: isAr ? 'ماكيناتي' : 'My machines'),
        Text(
          canReport
              ? canLogInternalStop(user)
                  ? (isAr ? 'دوس على الماكينة علشان تبلّغ عن عطل أو توقف' : 'Tap a machine to report a fault or a stop')
                  : (isAr ? 'دوس على الماكينة علشان تبلّغ عن عطل' : 'Tap a machine to report a breakdown')
              : (isAr ? 'دوس على الماكينة علشان تشوف تفاصيلها' : 'Tap a machine to see its details'),
          style: AppText.caption(context, color: colors.inkMuted),
        ),
        const SizedBox(height: AppSpace.xs),
        if (machines.length > 1) ...[
          SegmentedTabs<_MachineFilter>(
            selected: _filter,
            scrollable: false,
            onChanged: (f) => setState(() => _filter = f),
            items: [
              SegmentedTabItem(
                value: _MachineFilter.all,
                label: isAr ? 'الكل' : 'All',
                count: machines.length,
              ),
              SegmentedTabItem(
                value: _MachineFilter.stopped,
                label: isAr ? 'واقفة' : 'Stopped',
                count: machines.length - running,
              ),
              SegmentedTabItem(
                value: _MachineFilter.running,
                label: isAr ? 'شغالة' : 'Running',
                count: running,
              ),
            ],
          ),
          const SizedBox(height: AppSpace.xs),
        ],
        if (machineState is! MachineLoaded)
          const LoadingView(itemCount: 3)
        else if (machines.isEmpty)
          AppCard(
            child: EmptyView(
              compact: true,
              icon: Icons.precision_manufacturing_outlined,
              title: isAr ? 'مفيش ماكينات متسجلة عليك' : 'No machines assigned',
            ),
          )
        else if (shown.isEmpty)
          AppCard(
            child: EmptyView(
              compact: true,
              icon: Icons.check_circle_outline_rounded,
              title: isAr ? 'مفيش ماكينات هنا' : 'No machines here',
            ),
          )
        else
          for (final m in shown)
            Padding(
              key: ValueKey('row_${m.id}'),
              padding: const EdgeInsets.only(bottom: AppSpace.xs),
              child: SupervisorMachineRow(
                machine: m,
                hasOpenReport: reported.contains(m.id),
                onTap: () => _open(canReport ? SimpleBreakdownScreen(machine: m) : MachineDetailScreen(machineCode: m.code)),
              ),
            ),
        const SizedBox(height: AppSpace.xs),
        const HomeUpcomingRow(internalStops: true, stopReport: true),
      ],
    );
  }
}

/// One machine of the supervisor: status icon, name, code and, when there is
/// one, a "reported" mark so nobody reports the same breakdown twice.
class SupervisorMachineRow extends StatelessWidget {
  final MachineModel machine;
  final bool hasOpenReport;
  final VoidCallback onTap;

  const SupervisorMachineRow({
    super.key,
    required this.machine,
    required this.hasOpenReport,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final colors = CmmsColors.of(context);
    final isAr = context.isArabic;
    final state = MachineStatusStyle.of(machine.status, brightness: Theme.of(context).brightness);
    return RecordRow(
      key: Key('my_machine_${machine.code}'),
      code: machine.code,
      title: machine.name.isNotEmpty ? machine.name : machine.code,
      titleMaxLines: 1,
      tint: state.fg,
      icon: isoForDepartment(machine.effectiveDepartmentCode),
      badges: [
        if (hasOpenReport)
          StatusChip(
            label: isAr ? 'متبلّغ عنها' : 'Reported',
            fg: colors.warning,
            bg: colors.warning.withValues(alpha: 0.12),
            icon: Icons.campaign_outlined,
            compact: true,
          ),
      ],
      trailing: Text(
        context.tr(state.labelKey),
        style: AppText.heading(context, color: state.fg).copyWith(fontSize: 15),
      ),
      onTap: onTap,
    );
  }
}
