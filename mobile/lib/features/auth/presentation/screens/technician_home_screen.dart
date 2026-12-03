import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../core/localization/app_strings.dart';
import '../../../../core/theme/c_palette.dart';
import '../../../../core/widgets/c_kit.dart';
import '../../../assets/domain/enums/machine_status.dart';
import '../../../assets/domain/models/machine_model.dart';
import '../../../assets/presentation/cubit/machine_cubit.dart';
import '../../../assets/presentation/cubit/machine_state.dart';
import '../../../assets/presentation/screens/qr_machine_scanner_screen.dart';
import '../../../work_orders/domain/enums/priority.dart';
import '../../../work_orders/domain/enums/work_order_status.dart';
import '../../../work_orders/domain/logic/my_work_filter.dart';
import '../../../work_orders/domain/models/work_order_model.dart';
import '../../../work_orders/presentation/cubit/work_order_cubit.dart';
import '../../../work_orders/presentation/cubit/work_order_state.dart';
import '../../../work_orders/presentation/screens/technician_notifications_screen.dart';
import '../../../work_orders/presentation/screens/work_order_detail_screen.dart';
import '../../../work_orders/presentation/screens/work_orders_list_screen.dart';
import '../../domain/models/user_model.dart';
import '../cubit/auth_cubit.dart';
import '../cubit/auth_state.dart';
import '../widgets/home/home_kit.dart';

/// Concept C home dashboard for maintenance technicians.
///
/// Built from [WorkOrderCubit] orders assigned to the signed-in technician:
/// new (assigned), in-progress, a live repair timer and the next task.
class TechnicianHomeScreen extends StatelessWidget {
  const TechnicianHomeScreen({super.key});

  Future<void> _refresh(BuildContext context) async {
    await Future.wait([
      context.read<MachineCubit>().loadMachines(silent: true),
      context.read<WorkOrderCubit>().loadWorkOrders(silent: true),
    ]);
  }

  static Color _priorityColor(Priority p) {
    switch (p) {
      case Priority.critical:
        return CPalette.critical;
      case Priority.high:
        return CPalette.high;
      case Priority.medium:
        return CPalette.medium;
      case Priority.low:
        return CPalette.done;
    }
  }

  @override
  Widget build(BuildContext context) {
    final authState = context.watch<AuthCubit>().state;
    final user = authState is Authenticated ? authState.user : null;

    final woState = context.watch<WorkOrderCubit>().state;
    final machineState = context.watch<MachineCubit>().state;

    final loaded = woState is WorkOrderLoaded;
    final mine = woState is WorkOrderLoaded && user != null
        ? woState.allWorkOrders
            .where((w) => w.assignedToTechnicianId == user.id)
            .toList()
        : <WorkOrderModel>[];

    final assigned =
        mine.where((w) => w.status == WorkOrderStatus.assigned).toList();
    final inProgress = mine
        .where((w) =>
            w.status == WorkOrderStatus.inProgress ||
            w.status == WorkOrderStatus.pendingParts)
        .toList();
    final totalActiveWorkOrders = assigned.length + inProgress.length;
    final nextWorkOrder = pickNextWorkOrder(mine);

    final allMachines = machineState is MachineLoaded
        ? machineState.allMachines
        : const <MachineModel>[];
    final scopedMachines = user?.department != null
        ? allMachines.where((m) => m.department == user!.department).toList()
        : allMachines;
    final downMachinesCount = scopedMachines
        .where(
          (m) =>
              m.status == MachineStatus.downtimeProcess ||
              m.status == MachineStatus.downtimeMaintenance ||
              m.status == MachineStatus.underRepair,
        )
        .length;

    final machineById = <String, MachineModel>{
      for (final m in allMachines) m.id: m,
    };

    String num(int n) => loaded ? '$n' : '—';
    String mNum(int n) => machineState is MachineLoaded ? '$n' : '—';

    return HomeScaffold(
      header: HomeHeader(user: user),
      onRefresh: () => _refresh(context),
      children: [
        Row(
          children: [
            Expanded(
              child: CStatTile(
                key: const Key('tech_stat_work_orders'),
                value: num(totalActiveWorkOrders),
                label: context.tr('home_stat_work_orders'),
                valueColor: CPalette.blue,
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: CStatTile(
                key: const Key('tech_stat_requests'),
                value: num(assigned.length),
                label: context.tr('home_stat_requests'),
                valueColor: CPalette.high,
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: CStatTile(
                key: const Key('tech_stat_down_machines'),
                value: mNum(downMachinesCount),
                label: context.tr('home_stat_down_machines'),
                valueColor: CPalette.critical,
              ),
            ),
          ],
        ),
        const SizedBox(height: 14),
        if (nextWorkOrder != null)
          _TaskCard(
            key: const Key('tech_next_wo_card'),
            caption: context.tr('home_next_wo_title'),
            workOrder: nextWorkOrder,
            machine: machineById[nextWorkOrder.machineId],
            user: user,
            canStart: nextWorkOrder.status == WorkOrderStatus.assigned,
          )
        else
          CCard(
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
            child: HomeEmptyHint(
              icon: Icons.task_alt_rounded,
              text: context.tr('home_no_tasks'),
              subtext: context.tr('home_no_tasks_hint'),
            ),
          ),
        const SizedBox(height: 14),
        HomeShortcutRow(
          items: [
            HomeShortcut(
              icon: Icons.build_rounded,
              label: context.tr('home_shortcut_my_tasks'),
              // Technician tabs: 0 Home, 1 My tasks, 2 Notifications.
              onTap: () => homeGoToTab(
                context,
                1,
                () => const WorkOrdersListScreen(assignedOnly: true),
              ),
            ),
            HomeShortcut(
              icon: Icons.notifications_none_rounded,
              label: context.tr('home_shortcut_alerts'),
              onTap: () => homeGoToTab(
                context,
                2,
                () => const TechnicianNotificationsScreen(),
              ),
            ),
            HomeShortcut(
              icon: Icons.qr_code_scanner_rounded,
              label: context.tr('home_shortcut_qr'),
              onTap: () => Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (_) => const QrMachineScannerScreen(),
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

class _TaskCard extends StatelessWidget {
  final String caption;
  final WorkOrderModel workOrder;
  final MachineModel? machine;
  final UserModel? user;
  final bool canStart;

  const _TaskCard({
    super.key,
    required this.caption,
    required this.workOrder,
    required this.machine,
    required this.user,
    required this.canStart,
  });

  void _openDetails(BuildContext context) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => WorkOrderDetailScreen(workOrder: workOrder),
      ),
    );
  }

  void _acceptAndStart(BuildContext context) {
    final u = user;
    if (u == null) return;
    final navigator = Navigator.of(context);
    // Same behavior as the assignment alert card: start the repair, flag the
    // machine as under repair, then open the work order.
    context.read<WorkOrderCubit>().startRepair(workOrder.id, caller: u);
    context
        .read<MachineCubit>()
        .updateMachineStatus(workOrder.machineId, MachineStatus.underRepair);
    navigator.push(
      MaterialPageRoute(
        builder: (_) => WorkOrderDetailScreen(workOrder: workOrder),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final color = TechnicianHomeScreen._priorityColor(workOrder.priority);
    final machineLabel = machine == null
        ? workOrder.machineId
        : (machine!.name.isNotEmpty ? machine!.name : machine!.code);
    final subtitle = [
      homeWoCode(workOrder),
      machineLabel,
      context.trArgs('home_priority_inline', {
        'p': workOrder.priority.localizedName(context.isArabic),
      }),
    ].join(' · ');

    return CCard(
      padding: const EdgeInsets.fromLTRB(18, 16, 18, 18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            caption,
            style: TextStyle(
              color: color,
              fontSize: 13,
              fontWeight: FontWeight.w900,
            ),
          ),
          const SizedBox(height: 10),
          Text(
            workOrder.title,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: cTitleColor(context),
              fontSize: 18,
              fontWeight: FontWeight.w900,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            subtitle,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: cMutedColor(context),
              fontSize: 12.5,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              if (canStart) ...[
                Expanded(
                  child: CGradientButton(
                    label: context.tr('home_accept_start'),
                    solidColor: CPalette.done,
                    height: 46,
                    onPressed: () => _acceptAndStart(context),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: CSoftButton(
                    label: context.tr('home_details'),
                    height: 46,
                    onPressed: () => _openDetails(context),
                  ),
                ),
              ] else
                Expanded(
                  child: CGradientButton(
                    label: context.tr('home_continue'),
                    height: 46,
                    onPressed: () => _openDetails(context),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}
