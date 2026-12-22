import 'package:flutter_test/flutter_test.dart';
import 'package:orning_and_evening_remembrances/features/assets/domain/enums/department_type.dart';
import 'package:orning_and_evening_remembrances/features/assets/domain/enums/machine_status.dart';
import 'package:orning_and_evening_remembrances/features/assets/domain/models/machine_model.dart';
import 'package:orning_and_evening_remembrances/features/auth/data/mock_users.dart';
import 'package:orning_and_evening_remembrances/features/auth/domain/enums/user_role.dart';
import 'package:orning_and_evening_remembrances/features/work_orders/domain/enums/priority.dart';
import 'package:orning_and_evening_remembrances/features/work_orders/domain/enums/work_order_status.dart';
import 'package:orning_and_evening_remembrances/features/work_orders/domain/enums/work_order_type.dart';
import 'package:orning_and_evening_remembrances/features/work_orders/domain/logic/work_order_security_guard.dart';
import 'package:orning_and_evening_remembrances/features/work_orders/domain/models/work_order_model.dart';
import 'package:orning_and_evening_remembrances/features/work_orders/presentation/widgets/create_request/breakdown_fields.dart';
import 'package:orning_and_evening_remembrances/features/work_orders/presentation/widgets/work_order_tracker.dart';

WorkOrderModel _wo(WorkOrderStatus status, {DateTime? seen}) => WorkOrderModel(
      id: 'w', title: 't', description: '', machineId: 'm', type: WorkOrderType.breakdown, status: status,
      priority: Priority.high, createdAt: DateTime(2026, 5), acknowledgedAt: seen,
    );

void main() {
  const machine = MachineModel(id: 'DR03', code: 'DR03', name: 'Drawing', department: DepartmentType.drawing, subCategory: '', status: MachineStatus.running);

  test('the tracker moves one step at a time', () {
    expect(WorkOrderTracker.stepsDone(_wo(WorkOrderStatus.open)), 1);
    expect(WorkOrderTracker.stepsDone(_wo(WorkOrderStatus.open, seen: DateTime(2026, 5, 2))), 2);
    expect(WorkOrderTracker.stepsDone(_wo(WorkOrderStatus.pendingParts)), 3);
    expect(WorkOrderTracker.stepsDone(_wo(WorkOrderStatus.verified)), 4);
    expect(WorkOrderTracker.stepsDone(_wo(WorkOrderStatus.verifiedClosed)), WorkOrderTracker.stepCount);
  });

  test('common faults follow the chosen type and the title always names the machine', () {
    expect(commonFaultKeys('electrical'), isNot(contains('cwo_qf_belt_slip')));
    expect(commonFaultKeys('mechanical'), isNot(contains('cwo_qf_spark_arc')));
    expect(commonFaultKeys(null).toSet().length, 9);
    expect(breakdownTitle(machine, 'mechanical', '  ', true), startsWith('DR03: '));
    expect(breakdownTitle(machine, 'mechanical', ' قطع سلك ', true), 'DR03: قطع سلك');
  });

  test('the plant manager may report and close; a technician may do neither', () {
    final manager = MockUsers.maintenanceSupervisor.copyWith(role: UserRole.plantManager);
    final tech = MockUsers.maintenanceSupervisor.copyWith(role: UserRole.maintenanceTech);
    expect(() => WorkOrderSecurityGuard.validateCreate(manager, machine), returnsNormally);
    expect(() => WorkOrderSecurityGuard.validateApproveAndClose(manager), returnsNormally);
    expect(() => WorkOrderSecurityGuard.validateCreate(tech, machine), throwsA(anything));
    expect(() => WorkOrderSecurityGuard.validateApproveAndClose(tech), throwsA(anything));
  });
}
