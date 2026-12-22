import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../core/design/components/components.dart';
import '../../../../core/design/tokens.dart';
import '../../../../core/localization/app_strings.dart';
import '../../../../core/scope/department_scope_cubit.dart';
import '../../../../core/scope/department_scope_toggle.dart';
import '../../../assets/domain/models/machine_model.dart';
import '../../../assets/presentation/cubit/machine_cubit.dart';
import '../../../assets/presentation/cubit/machine_state.dart';
import '../../../work_orders/domain/models/work_order_model.dart';
import '../../../work_orders/presentation/cubit/work_order_cubit.dart';
import '../../../work_orders/presentation/cubit/work_order_state.dart';
import '../../../work_orders/domain/enums/work_order_type.dart';
import '../../../work_orders/domain/logic/my_work_filter.dart';
import '../cubit/auth_cubit.dart';
import '../cubit/auth_state.dart';
import '../widgets/home/home_kit.dart';
import '../widgets/home/home_sections.dart';
import '../widgets/home/repeat_failure_alert_card.dart';

/// Home for maintenance supervisors: report or get the report, where the
/// breakdowns stand, what needs a technician, what is waiting to be closed.
class SupervisorHomeScreen extends StatelessWidget {
  const SupervisorHomeScreen({super.key});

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
    final scope = DepartmentScopeCubit.maybeOf(context);
    final lockToOwn = DepartmentScopeCubit.evalLockedToOwnDept(
      user,
      showOther: scope?.state ?? false,
    );

    final machineState = context.watch<MachineCubit>().state;
    final woState = context.watch<WorkOrderCubit>().state;
    final machines = machineState is MachineLoaded
        ? machineState.allMachines
            .where((m) => !lockToOwn || (user != null && user.ownsDepartment(m.department)))
            .toList()
        : null;
    final byId = {for (final m in machines ?? const <MachineModel>[]) m.id: m};
    final breakdowns = woState is WorkOrderLoaded
        ? woState.allWorkOrders
            .where((w) => w.type == WorkOrderType.breakdown && (!lockToOwn || byId.containsKey(w.machineId)))
            .toList()
        : null;
    List<WorkOrderModel> stage(MyWorkTab tab) => breakdowns == null
        ? const []
        : filterMyWork(breakdowns, tab: tab, query: '', now: DateTime.now(), isSupervisor: true);

    return HomeScaffold(
      header: HomeHeader(user: user),
      onRefresh: () => _refresh(context),
      children: [
        const DepartmentScopeToggle(),
        const LeadActions(),
        const HomeUpcomingRow(internalStops: false),
        const SizedBox(height: AppSpace.sm),
        SectionHeader(title: isAr ? 'الأعطال' : 'Breakdowns'),
        const SizedBox(height: AppSpace.xs),
        WorkStageTiles(breakdowns: breakdowns),
        const SizedBox(height: AppSpace.sm),
        if (breakdowns == null) const LoadingView(itemCount: 2),
        HomeWorkOrderList(
          title: isAr ? 'جديدة محتاجة فني' : 'New, need a technician',
          orders: stage(MyWorkTab.requests),
          machineById: byId,
          tab: MyWorkTab.requests,
        ),
        HomeWorkOrderList(
          title: isAr ? 'خلصت: راجعها واقفلها' : 'Repaired: review and close',
          orders: stage(MyWorkTab.review),
          machineById: byId,
          tab: MyWorkTab.review,
        ),
        const RepeatFailureAlertCard(),
        SectionHeader(title: isAr ? 'الماكينات' : 'Machines'),
        const SizedBox(height: AppSpace.xs),
        MachineCountTiles(machines: machines),
        const SizedBox(height: AppSpace.xs),
        if (machines != null) DepartmentMap(machines: machines, order: user?.allDepartmentCodes ?? const []),
      ],
    );
  }
}
