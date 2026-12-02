import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../core/localization/app_strings.dart';
import '../../../../core/theme/c_palette.dart';
import '../../../../core/widgets/c_kit.dart';
import '../../../assets/domain/enums/machine_status.dart';
import '../../../assets/domain/enums/department_type.dart';
import '../../../work_orders/domain/enums/work_order_status.dart';
import '../../../assets/domain/models/machine_model.dart';
import '../../../assets/presentation/cubit/machine_cubit.dart';
import '../../../assets/presentation/cubit/machine_state.dart';
import '../../../assets/presentation/screens/plant_overview_screen.dart';
import '../../../assets/presentation/screens/qr_machine_scanner_screen.dart';
import '../../../work_orders/domain/models/work_order_model.dart';
import '../../../work_orders/presentation/cubit/work_order_cubit.dart';
import '../../../work_orders/presentation/cubit/work_order_state.dart';
import '../../../work_orders/presentation/screens/create_repair_request_screen.dart';
import '../../../work_orders/presentation/screens/work_orders_list_screen.dart';
import '../cubit/auth_cubit.dart';
import '../cubit/auth_state.dart';
import '../widgets/home/home_kit.dart';

/// Concept C home dashboard for line operators.
///
/// Everything is derived from the live cubits: the operator's department
/// (from the authenticated user), its machines ([MachineCubit]) and the work
/// orders raised against those machines ([WorkOrderCubit]).
class OperatorHomeScreen extends StatelessWidget {
  /// Maximum number of machine rows shown in the "your lines" card.
  static const int _maxRows = 6;

  const OperatorHomeScreen({super.key});

  Future<void> _refresh(BuildContext context) async {
    await Future.wait([
      context.read<MachineCubit>().loadMachines(silent: true),
      context.read<WorkOrderCubit>().loadWorkOrders(silent: true),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    final authState = context.watch<AuthCubit>().state;
    final user = authState is Authenticated ? authState.user : null;
    final dept = user?.department;

    final machineState = context.watch<MachineCubit>().state;
    final woState = context.watch<WorkOrderCubit>().state;

    final machinesLoaded = machineState is MachineLoaded;
    final List<MachineModel> machines = machineState is MachineLoaded
        ? machineState.allMachines
            .where((m) => dept == null || m.department == dept)
            .toList()
        : const [];
    final machineIds = machines.map((m) => m.id).toSet();

    final List<WorkOrderModel> deptOrders = woState is WorkOrderLoaded
        ? woState.allWorkOrders
            .where((w) => machineIds.contains(w.machineId))
            .toList()
        : const [];
    final openOrders = deptOrders.where((w) => w.status.isActive).toList();
    final machinesWithReport = openOrders.map((w) => w.machineId).toSet();

    final dataReady = machinesLoaded && woState is WorkOrderLoaded;
    String num(int n) => dataReady ? '$n' : '—';

    final running =
        machines.where((m) => m.status == MachineStatus.running).length;
    final idle = machines.where((m) => m.status == MachineStatus.idle).length;

    final shown = machines.take(_maxRows).toList();
    final hidden = machines.length - shown.length;

    return HomeScaffold(
      header: HomeHeader(user: user),
      onRefresh: () => _refresh(context),
      children: [
        HomeStatRow(
          stats: [
            (
              value: num(openOrders.length),
              label: context.tr('home_stat_open_reports'),
              color: CPalette.critical,
            ),
            (
              value: num(running),
              label: context.tr('home_stat_running'),
              color: CPalette.done,
            ),
            (
              value: num(idle),
              label: context.tr('home_stat_idle'),
              color: CPalette.assigned,
            ),
          ],
        ),
        const SizedBox(height: 14),
        CCard(
          padding: const EdgeInsets.fromLTRB(18, 16, 18, 18),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              CSectionTitle(
                dept == null
                    ? context.tr('home_shortcut_factory')
                    : context.trArgs('home_my_lines', {
                        'dept': dept.localizedName(context.isArabic),
                      }),
                trailing: Text(
                  context.trArgs('home_machines_count', {
                    'n': '${machines.length}',
                  }),
                  style: TextStyle(
                    color: cMutedColor(context),
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              const SizedBox(height: 12),
              if (!machinesLoaded)
                HomeEmptyHint(
                  icon: Icons.sync_rounded,
                  text: context.tr('home_loading_machines'),
                )
              else if (machines.isEmpty)
                HomeEmptyHint(
                  icon: Icons.precision_manufacturing_outlined,
                  text: context.tr('home_no_machines'),
                )
              else ...[
                for (final m in shown)
                  _MachineRow(
                    machine: m,
                    hasOpenReport: machinesWithReport.contains(m.id),
                  ),
                if (hidden > 0)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text(
                      context.trArgs('home_load_more', {'n': '$hidden'}),
                      style: TextStyle(
                        color: cMutedColor(context),
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
              ],
              const SizedBox(height: 14),
              CGradientButton(
                label: context.tr('home_new_breakdown'),
                icon: Icons.warning_amber_rounded,
                solidColor: CPalette.critical,
                height: 50,
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) => const CreateRepairRequestScreen(),
                  ),
                ),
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
              // Operator tabs: 0 Home, 1 Factory, 2 Work orders.
              onTap: () =>
                  homeGoToTab(context, 1, () => const PlantOverviewScreen()),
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
            HomeShortcut(
              icon: Icons.format_list_bulleted_rounded,
              label: context.tr('home_shortcut_my_reports'),
              onTap: () =>
                  homeGoToTab(context, 2, () => const WorkOrdersListScreen()),
            ),
          ],
        ),
      ],
    );
  }
}

class _MachineRow extends StatelessWidget {
  final MachineModel machine;
  final bool hasOpenReport;

  const _MachineRow({required this.machine, required this.hasOpenReport});

  @override
  Widget build(BuildContext context) {
    final color = homeMachineStatusColor(machine.status);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        children: [
          Container(
            width: 11,
            height: 11,
            decoration: BoxDecoration(color: color, shape: BoxShape.circle),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              machine.name.isNotEmpty ? machine.name : machine.code,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: cTitleColor(context),
                fontSize: 14,
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
          const SizedBox(width: 8),
          Flexible(
            child: Text(
              homeMachineStatusLabel(
                context,
                machine.status,
                hasOpenReport: hasOpenReport,
              ),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.end,
              style: TextStyle(
                color: color,
                fontSize: 12,
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
