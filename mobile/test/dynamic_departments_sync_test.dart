import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:orning_and_evening_remembrances/core/database/adapters/enum_adapters.dart';
import 'package:orning_and_evening_remembrances/core/database/adapters/machine_model_adapter.dart';
import 'package:orning_and_evening_remembrances/core/database/hive_boxes.dart';
import 'package:orning_and_evening_remembrances/core/departments/department_catalog.dart';
import 'package:orning_and_evening_remembrances/features/assets/data/datasources/machine_remote_mapper.dart';
import 'package:orning_and_evening_remembrances/features/assets/domain/enums/department_type.dart';
import 'package:orning_and_evening_remembrances/features/assets/domain/enums/machine_status.dart';
import 'package:orning_and_evening_remembrances/features/assets/domain/models/machine_model.dart';
import 'package:orning_and_evening_remembrances/features/auth/domain/enums/user_role.dart';
import 'package:orning_and_evening_remembrances/features/auth/domain/models/user_model.dart';

void main() {
  late Directory tempDir;

  setUpAll(() async {
    tempDir = await Directory.systemTemp.createTemp('cmms_dyn_dept_test_');
    Hive.init(tempDir.path);
    if (!Hive.isAdapterRegistered(2)) {
      Hive.registerAdapter(DepartmentTypeAdapter());
    }
    if (!Hive.isAdapterRegistered(3)) {
      Hive.registerAdapter(MachineStatusAdapter());
    }
    if (!Hive.isAdapterRegistered(4)) {
      Hive.registerAdapter(MachineModelAdapter());
    }
    await Hive.openBox(HiveBoxes.departmentsBox);
    await Hive.openBox<MachineModel>(HiveBoxes.machinesBox);
  });

  tearDownAll(() async {
    await Hive.close();
    if (tempDir.existsSync()) {
      tempDir.deleteSync(recursive: true);
    }
  });

  setUp(() async {
    await Hive.box(HiveBoxes.departmentsBox).clear();
    await Hive.box<MachineModel>(HiveBoxes.machinesBox).clear();
  });

  test('MachineRemoteMapper preserves custom departmentCode', () {
    final model = MachineRemoteMapper.fromSupabaseRow({
      'id': 'PK-01',
      'code': 'PK-01',
      'name': 'Packing Line 1',
      'department': 'packing',
      'status': 'running',
      'sub_category': 'Packing',
    });

    expect(model.effectiveDepartmentCode, 'packing');
    expect(model.department, DepartmentType.drawing); // enum fallback only
  });

  test('DepartmentCatalog resolves dynamic AR/EN names and reacts to upsert/delete', () async {
    await DepartmentCatalog.replaceAll([
      {'code': 'drawing', 'name_ar': 'السحب المعدل', 'name_en': 'Drawing Updated'},
      {'code': 'packing', 'name_ar': 'التعبئة', 'name_en': 'Packing'},
    ]);

    expect(DepartmentCatalog.labelFor('packing', isArabic: true), 'التعبئة');
    expect(DepartmentCatalog.labelFor('packing', isArabic: false), 'Packing');
    expect(DepartmentCatalog.labelFor('drawing', isArabic: true), 'السحب المعدل');

    await DepartmentCatalog.upsertRow({
      'code': 'packing',
      'name_ar': 'التعبئة والتغليف',
      'name_en': 'Packing & Wrapping',
    });
    expect(
      DepartmentCatalog.labelFor('packing', isArabic: true),
      'التعبئة والتغليف',
    );

    await DepartmentCatalog.deleteByCode('packing');
    expect(DepartmentCatalog.labelFor('packing', isArabic: true), 'packing');
  });

  test('MachineModelAdapter persists departmentCode in Hive', () async {
    final box = Hive.box<MachineModel>(HiveBoxes.machinesBox);
    const machine = MachineModel(
      id: 'PK-02',
      code: 'PK-02',
      name: 'Auto Packer',
      department: DepartmentType.drawing,
      departmentCode: 'packing',
      status: MachineStatus.running,
      subCategory: 'Packing',
    );
    await box.put(machine.id, machine);

    final restored = box.get('PK-02');
    expect(restored, isNotNull);
    expect(restored!.effectiveDepartmentCode, 'packing');
  });

  test('UserModel ownsDepartmentCode matches dynamic department', () {
    final user = UserModel.fromSupabaseProfile(
      {
        'id': 'u-1',
        'full_name': 'Packing Op',
        'role': 'OPERATOR',
        'department': 'packing',
      },
      email: 'op@energya.com',
    );
    expect(user.role, UserRole.operator);
    expect(user.effectiveDepartmentCode, 'packing');
    expect(user.ownsDepartmentCode('packing'), isTrue);
    expect(user.ownsDepartmentCode('drawing'), isFalse);
  });
}
