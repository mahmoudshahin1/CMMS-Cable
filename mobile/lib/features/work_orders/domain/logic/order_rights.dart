import '../../../../core/config/app_config.dart';
import '../../../assets/domain/models/machine_model.dart';
import '../../../auth/domain/enums/user_role.dart';
import '../../../auth/domain/models/user_model.dart';
import '../enums/work_order_status.dart';
import '../enums/work_order_type.dart';
import '../models/work_order_model.dart';

/// Who may review a repaired order: the admin's rule, in the person's own
/// departments for production, and never the one who did the repair.
bool canReviewOrder(WorkOrderModel wo, UserModel user, MachineModel? machine) {
  final config = AppConfig.instance;
  if (config.reviewerMustDiffer && wo.assignedToTechnicianId == user.id) return false;
  final role = user.role;
  if (!config.can(
    'order_close',
    orElse: role.isMaintenanceLead || role.isProductionLead || role == UserRole.plantManager,
  )) {
    return false;
  }
  final tested = wo.status == WorkOrderStatus.verified;
  if (!tested && wo.status != WorkOrderStatus.completed) return false;
  if (config.testRun == 'required' && !tested && _needsTest(wo)) return false;
  if (!role.isProductionSide) return true;
  // Production tries the machine first, then closes.
  return (tested || config.testRun == 'off' || !_needsTest(wo)) &&
      machine != null &&
      user.ownsDepartmentCode(machine.effectiveDepartmentCode);
}

/// Only a machine that broke is tried after the repair; a maintenance plan is not.
bool _needsTest(WorkOrderModel wo) => wo.type == WorkOrderType.breakdown || wo.type == WorkOrderType.corrective;

/// Who confirms the machine works after the repair.
bool canConfirmTest(WorkOrderModel wo, UserModel user, MachineModel? machine) {
  final config = AppConfig.instance;
  if (wo.status != WorkOrderStatus.completed || config.testRun == 'off' || !_needsTest(wo)) return false;
  if (!config.can('order_test', orElse: user.role.isProductionSide)) return false;
  if (!user.role.isProductionSide || (user.role == UserRole.operator && user.allDepartmentCodes.isEmpty)) return true;
  return machine != null && user.ownsDepartmentCode(machine.effectiveDepartmentCode);
}

/// Who may report a breakdown at all; the machine is checked on its own.
bool canCreateOrders(UserModel? user) =>
    user != null &&
    AppConfig.instance.can(
      'order_create',
      orElse: user.role.isProductionSide || user.role.isMaintenanceLead || user.role == UserRole.plantManager,
    );

/// Who may log an internal stop, on [machine] when it is known. It goes to nobody:
/// it only stays on the machine.
bool canLogInternalStop(UserModel? user, [MachineModel? machine]) =>
    user != null &&
    AppConfig.instance.internalStops != 'off' &&
    AppConfig.instance.can('stop_log', orElse: user.role.isProductionSide) &&
    (machine == null ||
        user.canActOnMachine(machine) &&
            // The server takes production's stops for their own departments only.
            (!user.role.isProductionSide || user.ownsDepartmentCode(machine.effectiveDepartmentCode)));

/// Whom the server shows a machine's internal stops: engineers and managers all of them,
/// production its own departments'. Anybody else would read an untrue zero.
bool seesInternalStops(UserModel? user, MachineModel machine) =>
    seesDepartmentStops(user, machine.effectiveDepartmentCode);

/// The same for a whole department.
bool seesDepartmentStops(UserModel? user, String? department) =>
    user != null &&
    (AppConfig.instance.isAdmin ||
        user.role == UserRole.plantManager ||
        user.role == UserRole.maintenanceEngineer ||
        user.role.isProductionSide && user.ownsDepartmentCode(department));

bool canAssignOrders(UserModel user) =>
    AppConfig.instance.can('order_assign', orElse: user.role.isMaintenanceLead);
