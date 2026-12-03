import 'package:flutter_test/flutter_test.dart';

import 'package:orning_and_evening_remembrances/features/work_orders/domain/enums/priority.dart';
import 'package:orning_and_evening_remembrances/features/work_orders/domain/enums/work_order_status.dart';
import 'package:orning_and_evening_remembrances/features/work_orders/domain/enums/work_order_type.dart';
import 'package:orning_and_evening_remembrances/features/work_orders/domain/logic/my_work_filter.dart';
import 'package:orning_and_evening_remembrances/features/work_orders/domain/models/work_order_model.dart';

WorkOrderModel _wo({
  required String id,
  String title = 'Motor fault',
  String machineId = 'm-1',
  WorkOrderStatus status = WorkOrderStatus.assigned,
  Priority priority = Priority.medium,
  String? assignee = 'tech-1',
  DateTime? createdAt,
  DateTime? dueAt,
}) {
  return WorkOrderModel(
    id: id,
    title: title,
    description: 'desc',
    machineId: machineId,
    type: WorkOrderType.breakdown,
    status: status,
    priority: priority,
    assignedToTechnicianId: assignee,
    createdAt: createdAt ?? DateTime.utc(2026, 12, 4, 8, 0),
    dueAt: dueAt,
  );
}

void main() {
  final now = DateTime.utc(2026, 12, 4, 12, 0, 0);

  test('filterMyWork filters per tab for technician and supervisor', () {
    final openUnassigned = _wo(
      id: 'wo-open',
      status: WorkOrderStatus.open,
      assignee: null,
      dueAt: now.add(const Duration(hours: 2)),
    );
    final assignedTech = _wo(
      id: 'wo-assigned',
      status: WorkOrderStatus.assigned,
      assignee: 'tech-1',
      dueAt: now.add(const Duration(hours: 2)),
    );
    final inProgress = _wo(
      id: 'wo-active',
      status: WorkOrderStatus.inProgress,
      dueAt: now.subtract(const Duration(minutes: 10)),
    );
    final pendingParts = _wo(
      id: 'wo-parts',
      status: WorkOrderStatus.pendingParts,
      dueAt: now.add(const Duration(hours: 5)),
    );
    final completedPastDue = _wo(
      id: 'wo-done',
      status: WorkOrderStatus.completed,
      dueAt: now.subtract(const Duration(hours: 3)),
    );

    final all = [
      openUnassigned,
      assignedTech,
      inProgress,
      pendingParts,
      completedPastDue,
    ];

    expect(
      filterMyWork(all, tab: MyWorkTab.all, query: '', now: now).length,
      5,
    );
    // Technician requests = assigned (not started)
    expect(
      filterMyWork(
        all,
        tab: MyWorkTab.requests,
        query: '',
        now: now,
        isSupervisor: false,
      ).map((w) => w.id),
      ['wo-assigned'],
    );
    // Supervisor requests = open + unassigned
    expect(
      filterMyWork(
        all,
        tab: MyWorkTab.requests,
        query: '',
        now: now,
        isSupervisor: true,
      ).map((w) => w.id),
      ['wo-open'],
    );
    // Active = inProgress + pendingParts
    expect(
      filterMyWork(
        all,
        tab: MyWorkTab.active,
        query: '',
        now: now,
      ).map((w) => w.id),
      ['wo-active', 'wo-parts'],
    );
    // Overdue = past due AND open/assigned/inProgress/pendingParts (not completed)
    expect(
      filterMyWork(
        all,
        tab: MyWorkTab.overdue,
        query: '',
        now: now,
      ).map((w) => w.id),
      ['wo-active'],
    );
  });

  test('overdue boundary: dueAt == now is NOT overdue, 1s earlier IS overdue', () {
    final exactNow = _wo(
      id: 'wo-exact',
      status: WorkOrderStatus.assigned,
      dueAt: now,
    );
    final oneSecPast = _wo(
      id: 'wo-past',
      status: WorkOrderStatus.assigned,
      dueAt: now.subtract(const Duration(seconds: 1)),
    );
    expect(isWorkOrderOverdue(exactNow, now), isFalse);
    expect(isWorkOrderOverdue(oneSecPast, now), isTrue);
  });

  test('filterMyWork searches by machine code, title, and WO number', () {
    final list = [
      _wo(id: 'abcdef12-0000', title: 'Wire break', machineId: 'm-dr01'),
      _wo(id: '99999999-0000', title: 'Belt slip', machineId: 'm-ex02'),
    ];
    final machines = {
      'm-dr01': (code: 'DR01', name: 'Copper Drawing 01'),
      'm-ex02': (code: 'EX02', name: 'Extruder Line 02'),
    };

    expect(
      filterMyWork(
        list,
        tab: MyWorkTab.all,
        query: 'dr01',
        now: now,
        machinesById: machines,
      ).map((w) => w.id),
      ['abcdef12-0000'],
    );
    expect(
      filterMyWork(
        list,
        tab: MyWorkTab.all,
        query: 'WO-ABCDEF',
        now: now,
        machinesById: machines,
      ).map((w) => w.id),
      ['abcdef12-0000'],
    );
    expect(
      filterMyWork(
        list,
        tab: MyWorkTab.all,
        query: 'belt',
        now: now,
        machinesById: machines,
      ).map((w) => w.id),
      ['99999999-0000'],
    );
  });

  test('pickNextWorkOrder prefers highest priority then earliest dueAt', () {
    final highEarly = _wo(
      id: 'high-early',
      priority: Priority.high,
      dueAt: now.add(const Duration(hours: 1)),
    );
    final critLate = _wo(
      id: 'crit-late',
      priority: Priority.critical,
      dueAt: now.add(const Duration(hours: 4)),
    );
    final critEarly = _wo(
      id: 'crit-early',
      priority: Priority.critical,
      dueAt: now.add(const Duration(hours: 2)),
    );

    expect(
      pickNextWorkOrder([highEarly, critLate, critEarly])?.id,
      'crit-early',
    );
  });
}
