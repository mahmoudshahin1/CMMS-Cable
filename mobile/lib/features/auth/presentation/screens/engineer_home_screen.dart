import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../core/design/components/components.dart';
import '../../../../core/design/tokens.dart';
import '../../../../core/localization/app_strings.dart';
import '../../../../core/scope/person_scope.dart';
import '../../../../core/widgets/factory_selector_bar.dart';
import '../../../assets/domain/models/machine_model.dart';
import '../../../assets/presentation/cubit/machine_cubit.dart';
import '../../../assets/presentation/cubit/machine_state.dart';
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

    final scope = PersonScope.of(context, user);
    final loaded = machineState is MachineLoaded;
    final all = loaded ? machineState.allMachines : const <MachineModel>[];
    final machines = all.where((m) => scope.seesMachine(m, ownOnly: true)).toList();
    final byId = {for (final m in all) m.id: m};
    final breakdowns = woState is WorkOrderLoaded && loaded
        ? scope.orders(woState.allWorkOrders.where((w) => w.type == WorkOrderType.breakdown), byId, ownOnly: true)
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
        const FactorySelectorBar(padding: EdgeInsets.only(bottom: AppSpace.xs)),
        const LeadActions(),
        HomeUpcomingRow(internalStops: isProduction || user?.role == UserRole.plantManager),
        const SizedBox(height: AppSpace.sm),
        SectionHeader(title: isAr ? 'الأعطال' : 'Breakdowns'),
        const SizedBox(height: AppSpace.xs),
        WorkStageTiles(breakdowns: breakdowns, ownDepartmentsOnly: true),
        const SizedBox(height: AppSpace.sm),
        HomeWorkOrderList(
          title: isAr ? 'مستنية منك تأكيد أو قفل' : 'Waiting for you to confirm or close',
          orders: waiting,
          machineById: byId,
          tab: MyWorkTab.review,
          ownDepartmentsOnly: true,
        ),
        SectionHeader(title: isAr ? 'الماكينات' : 'Machines'),
        const SizedBox(height: AppSpace.xs),
        MachineCountTiles(machines: loaded ? machines : null),
        const SizedBox(height: AppSpace.xs),
        if (!loaded)
          const LoadingView(itemCount: 2)
        else if (machines.isEmpty)
          AppCard(
            child: EmptyView(
              compact: true,
              icon: Icons.factory_outlined,
              title: isAr ? 'مفيش أقسام متسجلة عليك' : 'No departments assigned',
            ),
          )
        else
          DepartmentMap(machines: machines, order: user?.allDepartmentCodes ?? const []),
      ],
    );
  }
}
