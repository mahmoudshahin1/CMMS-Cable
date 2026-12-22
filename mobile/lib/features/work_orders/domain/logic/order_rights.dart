import '../../../../core/config/app_config.dart';
import '../../../assets/domain/models/machine_model.dart';
import '../../../auth/domain/enums/user_role.dart';
import '../../../auth/domain/models/user_model.dart';
import '../enums/work_order_status.dart';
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
  if (config.testRun == 'required' && !tested) return false;
  if (!role.isProductionSide) return true;
  // Production tries the machine first, then closes.
  return (tested || config.testRun == 'off') &&
      user.allDepartments.isNotEmpty &&
      machine != null &&
      user.ownsDepartment(machine.department);
}

/// Who confirms the machine works after the repair.
bool canConfirmTest(WorkOrderModel wo, UserModel user, MachineModel? machine) {
  final config = AppConfig.instance;
  if (wo.status != WorkOrderStatus.completed || config.testRun == 'off') return false;
  if (!config.can('order_test', orElse: user.role.isProductionSide)) return false;
  if (!user.role.isProductionSide || (user.role == UserRole.operator && user.allDepartments.isEmpty)) return true;
  return machine != null && user.ownsDepartment(machine.department);
}

bool canAssignOrders(UserModel user) =>
    AppConfig.instance.can('order_assign', orElse: user.role.isMaintenanceLead);
