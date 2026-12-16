import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:orning_and_evening_remembrances/core/database/adapters/enum_adapters.dart';
import 'package:orning_and_evening_remembrances/core/database/adapters/model_adapters.dart';
import 'package:orning_and_evening_remembrances/core/database/hive_boxes.dart';
import 'package:orning_and_evening_remembrances/features/auth/domain/enums/user_role.dart';
import 'package:orning_and_evening_remembrances/features/auth/domain/models/user_model.dart';
import 'package:orning_and_evening_remembrances/features/work_orders/data/datasources/hive_work_order_local_data_source.dart';
import 'package:orning_and_evening_remembrances/features/work_orders/data/datasources/work_order_remote_mapper.dart';
import 'package:orning_and_evening_remembrances/features/work_orders/data/repositories/hive_work_order_repository.dart';
import 'package:orning_and_evening_remembrances/features/work_orders/domain/enums/priority.dart';
import 'package:orning_and_evening_remembrances/features/work_orders/domain/enums/work_order_status.dart';
import 'package:orning_and_evening_remembrances/features/work_orders/domain/enums/work_order_type.dart';
import 'package:orning_and_evening_remembrances/features/work_orders/domain/models/work_order_model.dart';

void main() {
  late Directory tempDir;

  setUpAll(() async {
    tempDir = await Directory.systemTemp.createTemp('cmms_ack_test_');
    Hive.init(tempDir.path);
    if (!Hive.isAdapterRegistered(8)) Hive.registerAdapter(WorkOrderTypeAdapter());
    if (!Hive.isAdapterRegistered(9)) Hive.registerAdapter(WorkOrderStatusAdapter());
    if (!Hive.isAdapterRegistered(10)) Hive.registerAdapter(PriorityAdapter());
    if (!Hive.isAdapterRegistered(11)) Hive.registerAdapter(SparePartModelAdapter());
    if (!Hive.isAdapterRegistered(12)) Hive.registerAdapter(WorkOrderModelAdapter());
    if (!Hive.isAdapterRegistered(13)) Hive.registerAdapter(WorkOrderActivityLogAdapter());
    if (!Hive.isAdapterRegistered(14)) Hive.registerAdapter(PlantShiftAdapter());
    if (!Hive.isAdapterRegistered(15)) Hive.registerAdapter(EventChronologyAdapter());
    await Hive.openBox<WorkOrderModel>(HiveBoxes.workOrdersBox);
  });

  tearDownAll(() async {
    await Hive.close();
    if (tempDir.existsSync()) {
      tempDir.deleteSync(recursive: true);
    }
  });

  setUp(() async {
    await Hive.box<WorkOrderModel>(HiveBoxes.workOrdersBox).clear();
  });

  test('WorkOrderRemoteMapper parses acknowledged_at and acknowledged_by', () {
    final wo = WorkOrderRemoteMapper.fromSupabaseRow({
      'id': 'wo-1',
      'title': 'Belt slip',
      'description': 'Slip on capstan',
      'machine_id': 'DR01',
      'type': 'breakdown',
      'status': 'open',
      'priority': 'high',
      'created_at': '2026-12-16T08:00:00Z',
      'acknowledged_at': '2026-12-16T08:04:00Z',
      'acknowledged_by': 'maint-sup-1',
    });

    expect(wo.acknowledgedAt, DateTime.parse('2026-12-16T08:04:00Z'));
    expect(wo.acknowledgedById, 'maint-sup-1');
  });

  test('acknowledgeWorkOrder stamps once for maintenance lead and ignores non-maintenance roles', () async {
    final local = HiveWorkOrderLocalDataSource();
    final repo = HiveWorkOrderRepository(localDataSource: local);

    final wo = WorkOrderModel(
      id: 'wo-ack-1',
      title: 'Motor trip',
      description: 'Inverter overload',
      machineId: 'DR01',
      type: WorkOrderType.breakdown,
      status: WorkOrderStatus.open,
      priority: Priority.high,
      createdAt: DateTime.utc(2026, 12, 16, 8, 0),
    );
    await Hive.box<WorkOrderModel>(HiveBoxes.workOrdersBox).put(wo.id, wo);

    const prodSup = UserModel(
      id: 'prod-1',
      name: 'Prod Sup',
      email: 'prod@energya.com',
      role: UserRole.productionSupervisor,
    );
    await repo.acknowledgeWorkOrder(wo.id, caller: prodSup);
    var saved = await repo.getWorkOrderById(wo.id);
    expect(saved!.acknowledgedAt, isNull);

    const maintSup = UserModel(
      id: 'maint-1',
      name: 'Maint Sup',
      email: 'maint@energya.com',
      role: UserRole.maintenanceSupervisor,
    );
    await repo.acknowledgeWorkOrder(wo.id, caller: maintSup);
    saved = await repo.getWorkOrderById(wo.id);
    expect(saved!.acknowledgedAt, isNotNull);
    expect(saved.acknowledgedById, 'maint-1');
    final firstAck = saved.acknowledgedAt;

    // Second maintenance supervisor viewing must NOT overwrite first receipt
    const maintEng = UserModel(
      id: 'maint-2',
      name: 'Maint Eng',
      email: 'eng@energya.com',
      role: UserRole.maintenanceEngineer,
    );
    await repo.acknowledgeWorkOrder(wo.id, caller: maintEng);
    saved = await repo.getWorkOrderById(wo.id);
    expect(saved!.acknowledgedAt, firstAck);
    expect(saved.acknowledgedById, 'maint-1');
  });
}
