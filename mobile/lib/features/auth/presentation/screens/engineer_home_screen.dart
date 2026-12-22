import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../core/departments/department_catalog.dart';
import '../../../../core/design/app_typography.dart';
import '../../../../core/design/cmms_colors.dart';
import '../../../../core/design/components/components.dart';
import '../../../../core/design/tokens.dart';
import '../../../../core/localization/app_strings.dart';
import '../../../assets/domain/models/machine_model.dart';
import '../../../assets/presentation/cubit/machine_cubit.dart';
import '../../../assets/presentation/cubit/machine_state.dart';
import '../../../assets/presentation/screens/machine_list_screen.dart';
import '../../../work_orders/domain/enums/work_order_status.dart';
import '../../../work_orders/domain/enums/work_order_type.dart';
import '../../../work_orders/domain/logic/my_work_filter.dart';
import '../../../work_orders/presentation/cubit/work_order_cubit.dart';
import '../../../work_orders/presentation/cubit/work_order_state.dart';
import '../../domain/enums/user_role.dart';
import '../cubit/auth_cubit.dart';
import '../cubit/auth_state.dart';
import '../widgets/home/home_kit.dart';
import '../widgets/home/home_sections.dart';

/// Home for engineers and the plant manager: report or get the report, where
/// the breakdowns stand, then the machines of each department they hold.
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
    final isAr = context.isArabic;
    final authState = context.watch<AuthCubit>().state;
    final user = authState is Authenticated ? authState.user : null;
    final machineState = context.watch<MachineCubit>().state;
    final woState = context.watch<WorkOrderCubit>().state;

    final loaded = machineState is MachineLoaded;
    final machines = loaded
        ? machineState.allMachines
            .where((m) =>
                user == null || user.allDepartmentCodes.isEmpty || user.ownsDepartmentCode(m.effectiveDepartmentCode))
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

    final byId = {for (final m in machines) m.id: m};
    final breakdowns = woState is WorkOrderLoaded && loaded
        ? woState.allWorkOrders
            .where((w) => w.type == WorkOrderType.breakdown && byId.containsKey(w.machineId))
            .toList()
        : null;
    final isProduction = user?.role.isProductionSide ?? false;
    // Production tries the machine after a repair; maintenance and the plant manager then close.
    final waiting = [
      ...?breakdowns?.where((w) =>
          w.status == WorkOrderStatus.verified || w.status == WorkOrderStatus.completed),
    ];

    return HomeScaffold(
      header: HomeHeader(user: user),
      onRefresh: () => _refresh(context),
      children: [
        const LeadActions(),
        const SizedBox(height: AppSpace.sm),
        SectionHeader(title: isAr ? 'الأعطال' : 'Breakdowns'),
        const SizedBox(height: AppSpace.xs),
        WorkStageTiles(breakdowns: breakdowns),
        const SizedBox(height: AppSpace.sm),
        HomeWorkOrderList(
          title: isAr ? 'مستنية منك تأكيد أو قفل' : 'Waiting for you to confirm or close',
          orders: waiting,
          machineById: byId,
          tab: MyWorkTab.review,
        ),
        SectionHeader(title: isAr ? 'الماكينات' : 'Machines'),
        const SizedBox(height: AppSpace.xs),
        MachineCountTiles(machines: loaded ? machines : null),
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
          for (final c in codes)
            Padding(
              padding: const EdgeInsets.only(bottom: AppSpace.xs),
              child: _DeptCard(
                code: c,
                machines: groups[c]!,
                onTap: () => homeOpen(
                  context,
                  MachineListScreen(
                    title: DepartmentCatalog.labelFor(c, isArabic: isAr),
                    where: (m) => m.effectiveDepartmentCode == c && byId.containsKey(m.id),
                  ),
                ),
              ),
            ),
        const SizedBox(height: AppSpace.xs),
        HomeUpcomingRow(internalStops: isProduction || user?.role == UserRole.plantManager),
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
    final running = machines.where(isMachineRunning).length;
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
