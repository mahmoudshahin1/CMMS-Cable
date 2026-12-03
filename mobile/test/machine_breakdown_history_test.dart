import 'package:flutter_test/flutter_test.dart';
import 'package:orning_and_evening_remembrances/features/assets/domain/logic/breakdown_history.dart';
import 'package:orning_and_evening_remembrances/features/downtime/domain/enums/downtime_category.dart';
import 'package:orning_and_evening_remembrances/features/downtime/domain/models/downtime_log_model.dart';
import 'package:orning_and_evening_remembrances/features/work_orders/domain/enums/priority.dart';
import 'package:orning_and_evening_remembrances/features/work_orders/domain/enums/work_order_status.dart';
import 'package:orning_and_evening_remembrances/features/work_orders/domain/enums/work_order_type.dart';
import 'package:orning_and_evening_remembrances/features/work_orders/domain/models/work_order_model.dart';

WorkOrderModel _wo(String id, WorkOrderType type, DateTime at,
        {String? failureCode, int? downtime}) =>
    WorkOrderModel(
      id: id,
      title: 'WO $id',
      description: '',
      machineId: 'DR02',
      type: type,
      status: WorkOrderStatus.completed,
      priority: Priority.high,
      createdAt: at,
      failureCode: failureCode,
      downtimeMinutes: downtime,
    );

DowntimeLogModel _log(String id, DateTime at, {String? woId}) =>
    DowntimeLogModel(
      id: id,
      machineId: 'DR02',
      reportedById: 'u1',
      startTime: at,
      endTime: at.add(const Duration(minutes: 30)),
      category: DowntimeCategory.mechanicalBreakdown,
      reason: 'stop $id',
      workOrderId: woId,
    );

void main() {
  final t0 = DateTime.utc(2026, 12, 1, 8);

  test('2 breakdown WOs + 1 standalone downtime log => 3 rows, newest first', () {
    final rows = buildBreakdownHistory(
      workOrders: [
        _wo('a', WorkOrderType.breakdown, t0, failureCode: 'MECH-BRG', downtime: 45),
        _wo('b', WorkOrderType.corrective, t0.add(const Duration(days: 1))),
        _wo('pm', WorkOrderType.preventive, t0.add(const Duration(days: 2))),
      ],
      downtimeLogs: [
        _log('linked', t0, woId: 'a'), // belongs to WO a -> not a separate row
        _log('standalone', t0.add(const Duration(hours: 30))),
      ],
    );
    expect(rows.length, 3);
    expect(rows.map((r) => r.id).toList(), ['standalone', 'b', 'a']);
    expect(rows.last.isWorkOrder, isTrue);
    expect(rows.last.failureCode, 'MECH-BRG');
    expect(rows.last.downtimeMinutes, 45);
    expect(rows.first.isWorkOrder, isFalse);
    expect(rows.first.downtimeMinutes, 30);
  });

  test('WO without downtime_minutes falls back to its linked downtime log', () {
    final rows = buildBreakdownHistory(
      workOrders: [_wo('a', WorkOrderType.breakdown, t0)],
      downtimeLogs: [_log('linked', t0, woId: 'a')],
    );
    expect(rows.single.downtimeMinutes, 30);
  });
}
