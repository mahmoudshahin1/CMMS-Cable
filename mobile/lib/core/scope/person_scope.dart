import 'package:flutter/widgets.dart';

import '../../features/assets/domain/models/machine_model.dart';
import '../../features/auth/domain/enums/user_role.dart';
import '../../features/auth/domain/models/user_model.dart';
import '../../features/work_orders/domain/models/work_order_model.dart';
import 'department_scope_cubit.dart';
import 'factory_scope_cubit.dart';

/// What a person looks at now: their departments, the factory they chose.
/// The home numbers and the lists they open both ask this one rule.
class PersonScope {
  final UserModel? user;
  final bool showOther;

  /// 'all' or null: every factory the person may see.
  final String? factory;

  const PersonScope({required this.user, this.showOther = false, this.factory});

  factory PersonScope.of(BuildContext context, UserModel? user) => PersonScope(
        user: user,
        showOther: DepartmentScopeCubit.maybeOf(context)?.state ?? false,
        factory: FactoryScopeCubit.maybeOf(context)?.state,
      );

  bool get lockedToOwnDepartments => DepartmentScopeCubit.evalLockedToOwnDept(user, showOther: showOther);

  bool _inFactory(MachineModel m) {
    final u = user;
    if (u != null && !u.canAccessFactory(m.effectiveFactoryCode)) return false;
    return factory == null || factory == FactoryScopeCubit.allFactories || m.effectiveFactoryCode == factory;
  }

  /// [ownOnly] also leaves out departments a lead may see but does not hold.
  bool seesMachine(MachineModel m, {bool ownOnly = false}) {
    if (!_inFactory(m)) return false;
    final u = user;
    if (u == null) return true;
    if ((lockedToOwnDepartments || u.scopeLevel == 'machine') && !u.canActOnMachine(m)) return false;
    return !ownOnly || u.allDepartmentCodes.isEmpty || u.ownsDepartmentCode(m.effectiveDepartmentCode);
  }

  bool seesOrder(WorkOrderModel wo, MachineModel? machine, {bool assignedOnly = false, bool ownOnly = false}) {
    final u = user;
    if (assignedOnly || u?.role == UserRole.maintenanceTech) {
      return wo.assignedToTechnicianId == u?.id && (machine == null || _inFactory(machine));
    }
    if (machine != null) return seesMachine(machine, ownOnly: ownOnly);
    return !lockedToOwnDepartments && !(ownOnly && (u?.allDepartmentCodes.isNotEmpty ?? false));
  }

  List<WorkOrderModel> orders(
    Iterable<WorkOrderModel> all,
    Map<String, MachineModel> machineById, {
    bool assignedOnly = false,
    bool ownOnly = false,
  }) =>
      [
        for (final wo in all)
          if (seesOrder(wo, machineById[wo.machineId], assignedOnly: assignedOnly, ownOnly: ownOnly)) wo,
      ];
}
