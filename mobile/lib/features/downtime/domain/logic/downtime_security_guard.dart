import '../../../../core/errors/security_exceptions.dart';
import '../../../assets/domain/models/machine_model.dart';
import '../../../auth/domain/enums/user_role.dart';
import '../../../auth/domain/models/user_model.dart';

/// Domain security rules enforcing Role-Based Access Control (RBAC)
/// and department isolation for downtime log mutations.
class DowntimeSecurityGuard {
  /// Validates whether [caller] is authorized to create a downtime log for [machine].
  ///
  /// - [UserRole.operator] and [UserRole.productionSupervisor]: restricted to machines
  ///   in their assigned department (compared by code).
  /// - [UserRole.maintenanceSupervisor], [UserRole.plantManager], [UserRole.admin],
  ///   and [UserRole.supervisor]: authorized across all departments.
  /// - [UserRole.maintenanceTech]: strictly blocked (technicians do not log downtime).
  static void validateCreate(UserModel? caller, MachineModel machine) {
    if (caller == null) return;

    if (caller.role == UserRole.maintenanceTech) {
      throw UnauthorizedRoleException(
        requiredRole: 'Operator or Supervisor',
        actualRole: caller.role.name,
        message:
            'SECURITY ERROR: Maintenance Technicians cannot create downtime logs.',
      );
    }

    if (caller.role.isProductionSide) {
      if (caller.allDepartmentCodes.isNotEmpty &&
          !caller.ownsDepartmentCode(machine.effectiveDepartmentCode)) {
        throw UnauthorizedRoleException(
          requiredRole:
              '${caller.role.name} of ${machine.effectiveDepartmentCode}',
          actualRole:
              '${caller.role.name} of ${caller.effectiveDepartmentCode ?? ''}',
          message:
              'SECURITY ERROR: ${caller.role.name} can only report downtime for machines in their own department.',
        );
      }
    }
  }

  /// Validates whether [caller] is authorized to close a downtime log for [machine].
  ///
  /// - Option A (Supervisors only):
  ///   - [UserRole.productionSupervisor]: restricted to machines in their department.
  ///   - [UserRole.maintenanceSupervisor], [UserRole.plantManager], [UserRole.admin],
  ///     and [UserRole.supervisor]: authorized plant-wide.
  ///   - [UserRole.operator] and [UserRole.maintenanceTech]: unauthorized.
  static void validateClose(UserModel? caller, MachineModel machine) {
    if (caller == null) return;

    if (caller.role == UserRole.operator ||
        caller.role == UserRole.maintenanceTech) {
      throw UnauthorizedRoleException(
        requiredRole: 'Supervisor',
        actualRole: caller.role.name,
        message:
            'SECURITY ERROR: Operators and Technicians cannot close downtime logs.',
      );
    }

    if (caller.role.isProductionLead) {
      if (caller.allDepartmentCodes.isNotEmpty &&
          !caller.ownsDepartmentCode(machine.effectiveDepartmentCode)) {
        throw UnauthorizedRoleException(
          requiredRole:
              'Production Supervisor of ${machine.effectiveDepartmentCode}',
          actualRole:
              'Production Supervisor of ${caller.effectiveDepartmentCode ?? ''}',
          message:
              'SECURITY ERROR: Production Supervisors can only close downtime in their own department.',
        );
      }
    }
  }
}
