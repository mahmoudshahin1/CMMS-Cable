import 'repair_rights.dart';
import '../../../../core/config/app_config.dart';
import '../../../../core/errors/security_exceptions.dart';
import '../../../assets/domain/models/machine_model.dart';
import '../../../auth/domain/enums/user_role.dart';
import '../../../auth/domain/models/user_model.dart';
import '../enums/work_order_status.dart';
import '../models/work_order_model.dart';

/// Domain security rules enforcing Role-Based Access Control (RBAC)
/// across the 5-step maintenance handshake.
class WorkOrderSecurityGuard {
  /// The admin's answer when the app has it, otherwise the built-in rule.
  static bool _can(String action, bool builtIn) => AppConfig.instance.can(action, orElse: builtIn);

  static void validateCreate(UserModel? caller, [MachineModel? machine]) {
    if (caller != null &&
        !_can('order_create',
            caller.role.isProductionSide || caller.role.isMaintenanceLead || caller.role == UserRole.plantManager)) {
      throw UnauthorizedRoleException(
        requiredRole: 'Operator or Supervisor',
        actualRole: caller.role.name,
      );
    }

    if (caller != null &&
        caller.role.isProductionSide &&
        machine != null &&
        !caller.canActOnMachine(machine)) {
      throw UnauthorizedRoleException(
        requiredRole:
            '${caller.role.displayName} of ${machine.effectiveDepartmentCode}',
        actualRole:
            '${caller.role.displayName} of ${caller.effectiveDepartmentCode ?? ''}',
        message:
            'SECURITY ERROR: Production roles can only create work orders for authorized machines in their own factory/scope.',
      );
    }
  }

  static void validateAssign(UserModel? caller) {
    if (caller != null && !_can('order_assign', caller.role.isMaintenanceLead)) {
      throw UnauthorizedRoleException(
        requiredRole: 'Maintenance Supervisor',
        actualRole: caller.role.name,
        message:
            'SECURITY ERROR: Only Maintenance Supervisors or Engineers can assign technicians.',
      );
    }
  }

  static void validateStartRepair(UserModel caller, WorkOrderModel wo) {
    if (!_can('order_execute', caller.role == UserRole.maintenanceTech || caller.role.isMaintenanceLead)) {
      throw UnauthorizedRoleException(
        requiredRole: 'Maintenance Technician or Lead',
        actualRole: caller.role.name,
        message:
            'SECURITY ERROR: Only Maintenance Technicians or Leads can start repair work.',
      );
    }

    if (isOtherTrade(wo, caller)) {
      throw UnauthorizedRoleException(
        requiredRole: 'Supervisor of this trade',
        actualRole: caller.role.name,
        message: 'SECURITY ERROR: This fault is with the other trade; hand it over first.',
      );
    }

    final mayAssign = _can('order_assign', caller.role.isMaintenanceLead);
    if (wo.status == WorkOrderStatus.open) {
      if (!mayAssign) {
        throw UnauthorizedRoleException(
          requiredRole: 'Maintenance Lead',
          actualRole: caller.role.name,
          message:
              'SECURITY ERROR: You lack permission to start an unassigned work order.',
        );
      }
      return;
    }

    if (wo.assignedToTechnicianId != null &&
        wo.assignedToTechnicianId != caller.id &&
        !mayAssign) {
      throw UnassignedTechnicianException(
        expectedTechId: wo.assignedToTechnicianId!,
        actualTechId: caller.id,
        message:
            'SECURITY ERROR: This ticket is assigned to a different technician.',
      );
    }
  }

  static void validateAddSparePart(UserModel? caller, WorkOrderModel wo) {
    if (caller != null &&
        !_can('order_execute', caller.role == UserRole.maintenanceTech || caller.role.isMaintenanceLead)) {
      throw UnauthorizedRoleException(
        requiredRole: 'Maintenance Technician or Lead',
        actualRole: caller.role.name,
        message:
            'SECURITY ERROR: Only Maintenance Technicians or Leads can record spare parts.',
      );
    }

    // Who is on the job (the technician, the second trade, or a lead) is known
    // to the server; its refusal is shown to the person.
  }

  static void validateComplete(UserModel? caller, WorkOrderModel wo) {
    if (caller != null &&
        !_can('order_execute', caller.role == UserRole.maintenanceTech || caller.role.isMaintenanceLead)) {
      throw UnauthorizedRoleException(
        requiredRole: 'Maintenance Technician or Lead',
        actualRole: caller.role.name,
        message:
            'SECURITY ERROR: Only Maintenance Technicians or Leads can complete repairs.',
      );
    }

    if (caller != null &&
        wo.assignedToTechnicianId != null &&
        wo.assignedToTechnicianId != caller.id) {
      throw UnassignedTechnicianException(
        expectedTechId: wo.assignedToTechnicianId!,
        actualTechId: caller.id,
      );
    }
  }

  static void validateConfirmTestRun(UserModel caller, [MachineModel? machine]) {
    if (!_can('order_test', caller.role.isProductionSide)) {
      throw UnauthorizedRoleException(
        requiredRole: 'Operator or Production Lead',
        actualRole: caller.role.name,
        message:
            'SECURITY ERROR: Only Line Operators and Production Leads can confirm field test runs.',
      );
    }

    if (caller.role.isProductionSide &&
        caller.allDepartmentCodes.isNotEmpty &&
        machine != null &&
        !caller.ownsDepartmentCode(machine.effectiveDepartmentCode)) {
      throw UnauthorizedRoleException(
        requiredRole: '${caller.role.displayName} of ${machine.effectiveDepartmentCode}',
        actualRole: '${caller.role.displayName} of ${caller.effectiveDepartmentCode ?? ''}',
        message:
            'SECURITY ERROR: ${caller.role.displayName}s can only confirm field test runs for machines in their own department.',
      );
    }
  }

  static void validateApproveAndClose(UserModel caller) {
    if (!_can('order_close',
        caller.role.isMaintenanceLead || caller.role.isProductionLead || caller.role == UserRole.plantManager)) {
      throw UnauthorizedRoleException(
        requiredRole: 'Supervisor',
        actualRole: caller.role.name,
        message:
            'SECURITY ERROR: Only Supervisors or Engineers can approve and close work orders.',
      );
    }
  }

  static void validateReopen(UserModel caller, [MachineModel? machine]) {
    if (!_can('order_reopen',
        caller.role.isMaintenanceLead || caller.role.isProductionLead || caller.role == UserRole.plantManager)) {
      throw UnauthorizedRoleException(
        requiredRole: 'Supervisor or Engineer',
        actualRole: caller.role.name,
        message:
            'SECURITY ERROR: Only Supervisors or Engineers can reopen closed work orders.',
      );
    }
    if (caller.role.isProductionSide &&
        caller.allDepartmentCodes.isNotEmpty &&
        machine != null &&
        !caller.ownsDepartmentCode(machine.effectiveDepartmentCode)) {
      throw UnauthorizedRoleException(
        requiredRole:
            '${caller.role.displayName} of ${machine.effectiveDepartmentCode}',
        actualRole:
            '${caller.role.displayName} of ${caller.effectiveDepartmentCode ?? ''}',
        message:
            'SECURITY ERROR: Production roles can only reopen work orders for machines in their own department.',
      );
    }
  }
}
