import 'package:flutter_test/flutter_test.dart';
import 'package:orning_and_evening_remembrances/core/errors/security_exceptions.dart';
import 'package:orning_and_evening_remembrances/features/assets/domain/enums/department_type.dart';
import 'package:orning_and_evening_remembrances/features/assets/domain/enums/machine_status.dart';
import 'package:orning_and_evening_remembrances/features/assets/domain/models/machine_model.dart';
import 'package:orning_and_evening_remembrances/features/auth/domain/enums/user_role.dart';
import 'package:orning_and_evening_remembrances/features/auth/domain/models/user_model.dart';
import 'package:orning_and_evening_remembrances/features/work_orders/data/datasources/work_order_outbox_factory.dart';
import 'package:orning_and_evening_remembrances/features/work_orders/domain/enums/priority.dart';
import 'package:orning_and_evening_remembrances/features/work_orders/domain/enums/work_order_status.dart';
import 'package:orning_and_evening_remembrances/features/work_orders/domain/enums/work_order_type.dart';
import 'package:orning_and_evening_remembrances/features/work_orders/domain/logic/work_order_handshake_mutator.dart';
import 'package:orning_and_evening_remembrances/features/work_orders/domain/logic/work_order_security_guard.dart';
import 'package:orning_and_evening_remembrances/features/work_orders/domain/logic/work_order_state_machine.dart';
import 'package:orning_and_evening_remembrances/features/work_orders/domain/models/failure_category.dart';
import 'package:orning_and_evening_remembrances/features/work_orders/domain/models/work_order_model.dart';

void main() {
  final machineExtrusion = MachineModel(
    id: 'm-ext',
    code: 'EXT-01',
    name: 'Extruder 01',
    department: DepartmentType.extrusion,
    status: MachineStatus.running,
    subCategory: 'Extruder',
    lastMaintenanceAt: DateTime(2026, 12, 1),
  );

  final machineCcv = MachineModel(
    id: 'm-ccv',
    code: 'CCV-01',
    name: 'CCV Line 01',
    department: DepartmentType.ccv,
    status: MachineStatus.running,
    subCategory: 'CCV',
    lastMaintenanceAt: DateTime(2026, 12, 1),
  );

  const dualDeptEngineer = UserModel(
    id: 'eng-1',
    name: 'Mahmoud El-Shehat',
    email: 'mahmoud@plant.local',
    role: UserRole.productionEngineer,
    department: DepartmentType.extrusion,
    extraDepartments: [DepartmentType.ccv],
  );

  const singleDeptSup = UserModel(
    id: 'sup-1',
    name: 'Prod Sup',
    email: 'sup@plant.local',
    role: UserRole.productionSupervisor,
    department: DepartmentType.drawing,
  );

  const maintSup = UserModel(
    id: 'msup-1',
    name: 'Maint Sup',
    email: 'msup@plant.local',
    role: UserRole.maintenanceSupervisor,
  );

  const operatorUser = UserModel(
    id: 'op-1',
    name: 'Operator',
    email: 'op@plant.local',
    role: UserRole.operator,
    department: DepartmentType.extrusion,
  );

  group('UserModel extraDepartments & ownsDepartment', () {
    test('dual-department engineer owns primary and extra departments', () {
      expect(
        dualDeptEngineer.allDepartments,
        equals([DepartmentType.extrusion, DepartmentType.ccv]),
      );
      expect(dualDeptEngineer.ownsDepartment(DepartmentType.extrusion), isTrue);
      expect(dualDeptEngineer.ownsDepartment(DepartmentType.ccv), isTrue);
      expect(dualDeptEngineer.ownsDepartment(DepartmentType.drawing), isFalse);
      expect(dualDeptEngineer.ownsDepartment(null), isFalse);
    });

    test('fromSupabaseProfile parses extra_departments cleanly', () {
      final parsed = UserModel.fromSupabaseProfile(
        {
          'id': 'u-1',
          'full_name': 'Dual Eng',
          'role': 'PRODUCTION_ENGINEER',
          'department': 'extrusion',
          'extra_departments': ['ccv', 'extrusion'],
          'must_change_password': true,
        },
        email: 'eng@plant.local',
      );
      expect(parsed.department, DepartmentType.extrusion);
      expect(parsed.extraDepartments, [DepartmentType.ccv, DepartmentType.extrusion]);
      expect(parsed.allDepartments, [DepartmentType.extrusion, DepartmentType.ccv]);
      expect(parsed.ownsDepartment(DepartmentType.ccv), isTrue);
      expect(parsed.mustChangePassword, isTrue);
      expect(parsed.copyWith(mustChangePassword: false).mustChangePassword, isFalse);
    });

    test('WorkOrderSecurityGuard allows dual-dept engineer on both depts', () {
      expect(
        () => WorkOrderSecurityGuard.validateCreate(
          dualDeptEngineer,
          machineExtrusion,
        ),
        returnsNormally,
      );
      expect(
        () => WorkOrderSecurityGuard.validateCreate(
          dualDeptEngineer,
          machineCcv,
        ),
        returnsNormally,
      );
      expect(
        () => WorkOrderSecurityGuard.validateCreate(
          singleDeptSup,
          machineCcv,
        ),
        throwsA(isA<UnauthorizedRoleException>()),
      );
    });

    test('WorkOrderSecurityGuard.validateConfirmTestRun allows own-dept prod side and blocks other-dept or maintenance', () {
      expect(
        () => WorkOrderSecurityGuard.validateConfirmTestRun(
          operatorUser,
          machineExtrusion,
        ),
        returnsNormally,
      );
      expect(
        () => WorkOrderSecurityGuard.validateConfirmTestRun(
          dualDeptEngineer,
          machineCcv,
        ),
        returnsNormally,
      );
      expect(
        () => WorkOrderSecurityGuard.validateConfirmTestRun(
          singleDeptSup,
          machineExtrusion,
        ),
        throwsA(isA<UnauthorizedRoleException>()),
      );
      expect(
        () => WorkOrderSecurityGuard.validateConfirmTestRun(
          maintSup,
          machineExtrusion,
        ),
        throwsA(isA<UnauthorizedRoleException>()),
      );
    });
  });

  group('reopen_work_order', () {
    final completedAt = DateTime(2026, 12, 8, 10, 0);
    final closedWo = WorkOrderModel(
      id: 'wo-1',
      machineId: 'm-ext',
      title: 'Motor overheat',
      description: 'High temp',
      type: WorkOrderType.breakdown,
      priority: Priority.high,
      status: WorkOrderStatus.verifiedClosed,
      createdAt: DateTime(2026, 12, 8, 8, 0),
      completedAt: completedAt,
      assignedToTechnicianId: 'tech-1',
      version: 4,
    );

    test('state machine allows verifiedClosed -> open', () {
      expect(
        WorkOrderStateMachine.canTransition(
          WorkOrderStatus.verifiedClosed,
          WorkOrderStatus.open,
        ),
        isTrue,
      );
      expect(
        WorkOrderStateMachine.canTransition(
          WorkOrderStatus.verifiedClosed,
          WorkOrderStatus.inProgress,
        ),
        isFalse,
      );
    });

    test('security guard blocks operator and other-dept prod supervisor', () {
      expect(
        () => WorkOrderSecurityGuard.validateReopen(
          operatorUser,
          machineExtrusion,
        ),
        throwsA(isA<UnauthorizedRoleException>()),
      );
      expect(
        () => WorkOrderSecurityGuard.validateReopen(
          singleDeptSup,
          machineExtrusion,
        ),
        throwsA(isA<UnauthorizedRoleException>()),
      );
      expect(
        () => WorkOrderSecurityGuard.validateReopen(
          dualDeptEngineer,
          machineExtrusion,
        ),
        returnsNormally,
      );
      expect(
        () => WorkOrderSecurityGuard.validateReopen(
          maintSup,
          machineExtrusion,
        ),
        returnsNormally,
      );
    });

    test('mutator transitions to open like a new report, appends REOPENED log', () {
      final reopened = WorkOrderHandshakeMutator.applyReopen(
        closedWo,
        'Fault recurred after 2 hours',
        maintSup,
        machine: machineExtrusion,
      );
      expect(reopened.status, WorkOrderStatus.open);
      expect(reopened.completedAt, isNull);
      expect(reopened.assignedToTechnicianId, isNull);
      // The server raises the version, not the phone.
      expect(reopened.version, 4);
      expect(WorkOrderOutboxFactory.reopen(reopened, reason: 'x').expectedVersion, 4);
      expect(reopened.reviewNote, 'Fault recurred after 2 hours');
      expect(reopened.activityLogs.last.stepName, 'REOPENED');
    });

    test('outbox factory creates reopen_work_order command', () {
      final cmd = WorkOrderOutboxFactory.reopen(
        closedWo,
        reason: 'Recurred',
      );
      expect(cmd.commandType, 'reopen_work_order');
      expect(cmd.aggregateId, 'wo-1');
      expect(cmd.payload['reason'], 'Recurred');
      expect(cmd.expectedVersion, 4);
    });
  });

  group('Milestone D breakdown types', () {
    test('kBreakdownTypes has exactly 3 options and maps to failureCategories', () {
      expect(
        kBreakdownTypes.map((e) => e.code).toList(),
        equals(['mechanical', 'electrical', 'mechanical_electrical']),
      );
      expect(breakdownTypeToCategories('mechanical'), ['mechanical']);
      expect(breakdownTypeToCategories('electrical'), ['electrical']);
      expect(
        breakdownTypeToCategories('mechanical_electrical'),
        ['mechanical', 'electrical'],
      );
      expect(
        breakdownTypeFromCategories(['mechanical', 'electrical']),
        'mechanical_electrical',
      );
    });
  });
}
