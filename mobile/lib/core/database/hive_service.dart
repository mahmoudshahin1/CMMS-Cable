import 'package:flutter/foundation.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'hive_boxes.dart';
import 'adapters/enum_adapters.dart';
import 'adapters/model_adapters.dart';
import '../seed/factory_seed_data.dart';
import '../../features/assets/domain/models/machine_model.dart';
import '../../features/auth/domain/models/user_model.dart';
import '../../features/downtime/domain/models/downtime_log_model.dart';
import '../../features/work_orders/domain/models/work_order_model.dart';
import '../../features/assets/domain/models/process_log_model.dart';
import '../sync/outbox/outbox_command.dart';
import '../auth/user_directory_helper.dart';

class HiveService {
  static Future<void> init() async {
    await Hive.initFlutter();

    // Register Enum Adapters
    Hive.registerAdapter(UserRoleAdapter());
    Hive.registerAdapter(DepartmentTypeAdapter());
    Hive.registerAdapter(MachineStatusAdapter());
    Hive.registerAdapter(DowntimeCategoryAdapter());
    Hive.registerAdapter(WorkOrderTypeAdapter());
    Hive.registerAdapter(WorkOrderStatusAdapter());
    Hive.registerAdapter(PriorityAdapter());
    Hive.registerAdapter(PlantShiftAdapter());
    Hive.registerAdapter(OutboxCommandStatusAdapter());

    // Register Model Adapters
    Hive.registerAdapter(UserModelAdapter());
    Hive.registerAdapter(MachineModelAdapter());
    Hive.registerAdapter(ProcessLogModelAdapter());
    Hive.registerAdapter(DowntimeLogModelAdapter());
    Hive.registerAdapter(SparePartModelAdapter());
    Hive.registerAdapter(WorkOrderModelAdapter());
    Hive.registerAdapter(WorkOrderActivityLogAdapter());
    Hive.registerAdapter(EventChronologyAdapter());
    Hive.registerAdapter(OutboxCommandAdapter());

    // Open Boxes
    final machinesBox = await Hive.openBox<MachineModel>(HiveBoxes.machinesBox);
    final usersBox = await Hive.openBox<UserModel>(HiveBoxes.usersBox);
    await Hive.openBox<DowntimeLogModel>(HiveBoxes.downtimeLogsBox);
    final workOrdersBox = await Hive.openBox<WorkOrderModel>(HiveBoxes.workOrdersBox);
    await Hive.openBox<ProcessLogModel>(HiveBoxes.processLogsBox);
    await Hive.openBox(HiveBoxes.settingsBox);
    await Hive.openBox<OutboxCommand>(HiveBoxes.outboxCommandsBox);
    await Hive.openBox(HiveBoxes.departmentsBox);
    await Hive.openBox(HiveBoxes.factoriesBox);
    await Hive.openBox(HiveBoxes.userMachineAssignmentsBox);

    // Populate initial factory machines seed data if empty
    if (machinesBox.isEmpty) {
      final initialMachines = FactorySeedData.getInitialMachines();
      for (final machine in initialMachines) {
        await machinesBox.put(machine.id, machine);
      }
    }

    // Sample people are only for working on the app. Earlier versions stored
    // them on every phone, where they could be given real work.
    for (final user in FactorySeedData.getInitialUsers()) {
      if (kReleaseMode) {
        if (usersBox.get(user.id) == user) await usersBox.delete(user.id);
      } else if (!usersBox.containsKey(user.id)) {
        await usersBox.put(user.id, user);
      }
    }
    UserDirectoryHelper.registerUsers(usersBox.values);

    // Earlier versions stored these sample orders on every phone, where they
    // looked like real breakdowns.
    await workOrdersBox.deleteAll(_sampleWorkOrderIds);
  }

  static const _sampleWorkOrderIds = [
    'WO-ELEC-001',
    'WO-ELEC-002',
    'WO-MECH-001',
    'WO-MECH-002',
    'WO-DR-003',
  ];
}
