import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:orning_and_evening_remembrances/core/database/adapters/enum_adapters.dart';
import 'package:orning_and_evening_remembrances/core/database/adapters/machine_model_adapter.dart';
import 'package:orning_and_evening_remembrances/core/database/adapters/user_model_adapter.dart';
import 'package:orning_and_evening_remembrances/core/database/hive_boxes.dart';
import 'package:orning_and_evening_remembrances/core/departments/department_catalog.dart';
import 'package:orning_and_evening_remembrances/core/factories/factory_catalog.dart';
import 'package:orning_and_evening_remembrances/core/scope/factory_scope_cubit.dart';
import 'package:orning_and_evening_remembrances/features/assets/data/datasources/machine_remote_mapper.dart';
import 'package:orning_and_evening_remembrances/features/assets/domain/enums/department_type.dart';
import 'package:orning_and_evening_remembrances/features/assets/domain/enums/machine_status.dart';
import 'package:orning_and_evening_remembrances/features/assets/domain/models/machine_model.dart';
import 'package:orning_and_evening_remembrances/features/auth/domain/enums/user_role.dart';
import 'package:orning_and_evening_remembrances/features/auth/domain/models/user_model.dart';

void main() {
  late Directory tempDir;

  setUpAll(() async {
    tempDir = await Directory.systemTemp.createTemp('cmms_multi_factory_test_');
    Hive.init(tempDir.path);
    if (!Hive.isAdapterRegistered(0)) Hive.registerAdapter(UserRoleAdapter());
    if (!Hive.isAdapterRegistered(1)) Hive.registerAdapter(UserModelAdapter());
    if (!Hive.isAdapterRegistered(2)) Hive.registerAdapter(DepartmentTypeAdapter());
    if (!Hive.isAdapterRegistered(3)) Hive.registerAdapter(MachineStatusAdapter());
    if (!Hive.isAdapterRegistered(4)) Hive.registerAdapter(MachineModelAdapter());
    await Hive.openBox(HiveBoxes.settingsBox);
    await Hive.openBox(HiveBoxes.factoriesBox);
    await Hive.openBox(HiveBoxes.departmentsBox);
    await Hive.openBox<MachineModel>(HiveBoxes.machinesBox);
    await Hive.openBox<UserModel>(HiveBoxes.usersBox);
    await Hive.openBox(HiveBoxes.userMachineAssignmentsBox);
  });

  test('the shift of a person comes from the server and stays on the phone', () async {
    final user = UserModel.fromSupabaseProfile(
        const {'id': 'u-shift', 'full_name': 'A', 'role': 'OPERATOR', 'shift': 2}, email: 'a@test.local');
    final box = Hive.box<UserModel>(HiveBoxes.usersBox);
    await box.put(user.id, user);
    await box.close();
    final kept = (await Hive.openBox<UserModel>(HiveBoxes.usersBox)).get('u-shift');
    expect(kept?.shift, 2);
  });

  tearDownAll(() async {
    await Hive.close();
    if (tempDir.existsSync()) {
      tempDir.deleteSync(recursive: true);
    }
  });

  setUp(() async {
    await Hive.box(HiveBoxes.settingsBox).clear();
    await Hive.box(HiveBoxes.factoriesBox).clear();
    await Hive.box(HiveBoxes.departmentsBox).clear();
    await Hive.box<MachineModel>(HiveBoxes.machinesBox).clear();
    await Hive.box(HiveBoxes.userMachineAssignmentsBox).clear();
  });

  const powerMachine = MachineModel(
    id: 'DR01',
    code: 'DR01',
    name: 'Drawing 1',
    department: DepartmentType.drawing,
    departmentCode: 'drawing',
    factoryCode: 'power',
    status: MachineStatus.running,
    subCategory: 'Drawing',
  );

  const telecomEx11 = MachineModel(
    id: 'T-EX11',
    code: 'T-EX11',
    name: 'EX11',
    department: DepartmentType.extrusion,
    departmentCode: 'telecom_extrusion',
    factoryCode: 'telecom',
    status: MachineStatus.running,
    subCategory: 'Extrusion',
  );

  const telecomEx12 = MachineModel(
    id: 'T-EX12',
    code: 'T-EX12',
    name: 'EX12',
    department: DepartmentType.extrusion,
    departmentCode: 'telecom_extrusion',
    factoryCode: 'telecom',
    status: MachineStatus.running,
    subCategory: 'Extrusion',
  );

  test('a department alone gives its factory, as on the server', () {
    const supervisor = UserModel(
      id: 'u-9004',
      name: 'New Supervisor',
      email: '9004@energya.local',
      role: UserRole.productionSupervisor,
      departmentCode: 'tel_extrusion',
    );
    expect(supervisor.accessibleFactoryCodes, ['telecom']);
    expect(supervisor.canAccessFactory('telecom'), isTrue);
    expect(supervisor.canAccessFactory('power'), isFalse);

    const engineer = UserModel(
      id: 'u-9005',
      name: 'Two Factories',
      email: '9005@energya.local',
      role: UserRole.productionEngineer,
      departmentCode: 'drawing',
      extraDepartmentCodes: ['tel_twisting'],
    );
    expect(engineer.accessibleFactoryCodes, ['power', 'telecom']);
  });

  test('Telecom shift supervisor (scopeLevel=machine) acts ONLY on assigned machine', () {
    const shiftSup = UserModel(
      id: 'u-9001',
      name: 'Shift Supervisor',
      email: '9001@energya.local',
      role: UserRole.productionSupervisor,
      departmentCode: 'telecom_extrusion',
      factoryCode: 'telecom',
      factoryAccess: ['telecom'],
      scopeLevel: 'machine',
      assignedMachineIds: ['T-EX11'],
    );

    expect(shiftSup.isCrossFactory, isFalse);
    expect(shiftSup.canAccessFactory('telecom'), isTrue);
    expect(shiftSup.canAccessFactory('power'), isFalse);
    expect(shiftSup.canActOnMachine(telecomEx11), isTrue);
    expect(shiftSup.canActOnMachine(telecomEx12), isFalse);
    expect(shiftSup.canActOnMachine(powerMachine), isFalse);
  });

  test('Telecom General Supervisor acts on owned areas/machines and cannot cross into Power', () {
    const gs9002 = UserModel(
      id: 'u-9002',
      name: 'General Supervisor',
      email: '9002@energya.local',
      role: UserRole.productionSupervisor,
      departmentCode: 'telecom_extrusion',
      factoryCode: 'telecom',
      factoryAccess: ['telecom'],
      scopeLevel: 'department',
      assignedMachineIds: ['T-EX11', 'T-EX12', 'T-EX13', 'T-EX14'],
    );

    expect(gs9002.canAccessFactory('telecom'), isTrue);
    expect(gs9002.canAccessFactory('power'), isFalse);
    expect(gs9002.canActOnMachine(telecomEx11), isTrue);
    expect(gs9002.canActOnMachine(telecomEx12), isTrue);
    expect(gs9002.canActOnMachine(powerMachine), isFalse);
  });

  test('Maintenance & Admin act across both Power and Telecom factories', () {
    const maint = UserModel(
      id: 'u-maint',
      name: 'Anwar',
      email: 'anwar@energya.local',
      role: UserRole.maintenanceEngineer,
      factoryAccess: ['power', 'telecom'],
      scopeLevel: 'factory',
    );
    const admin = UserModel(
      id: 'u-admin',
      name: 'Mahmoud Shahin',
      email: 'mahmoud.shahin@energya.local',
      role: UserRole.plantManager,
    );

    expect(maint.isCrossFactory, isTrue);
    expect(maint.canActOnMachine(powerMachine), isTrue);
    expect(maint.canActOnMachine(telecomEx11), isTrue);

    expect(admin.isCrossFactory, isTrue);
    expect(admin.canActOnMachine(powerMachine), isTrue);
    expect(admin.canActOnMachine(telecomEx11), isTrue);
  });

  test('FactoryCatalog & DepartmentCatalog filter departments by factory_code', () async {
    await FactoryCatalog.replaceAll([
      {'code': 'power', 'name_ar': 'مصنع القدرة', 'name_en': 'Power', 'sort_order': 1},
      {'code': 'telecom', 'name_ar': 'مصنع الاتصالات', 'name_en': 'Telecom', 'sort_order': 2},
    ]);
    await DepartmentCatalog.replaceAll([
      {'code': 'drawing', 'name_ar': 'السحب', 'name_en': 'Drawing', 'factory_code': 'power'},
      {'code': 'telecom_bunching', 'name_ar': 'تجميع', 'name_en': 'Bunching', 'factory_code': 'telecom'},
    ]);

    expect(DepartmentCatalog.getAllForFactory('power').map((d) => d.code), ['drawing']);
    expect(DepartmentCatalog.getAllForFactory('telecom').map((d) => d.code), ['telecom_bunching']);
    expect(DepartmentCatalog.getAllForFactory('all').length, 2);
  });

  test('MachineRemoteMapper and MachineModelAdapter preserve factoryCode', () async {
    final mapped = MachineRemoteMapper.fromSupabaseRow({
      'id': 'T-BN01',
      'code': 'T-BN01',
      'name': 'Buncher 1',
      'department': 'telecom_bunching',
      'factory_code': 'telecom',
      'status': 'running',
    });
    expect(mapped.effectiveFactoryCode, 'telecom');

    final box = Hive.box<MachineModel>(HiveBoxes.machinesBox);
    await box.put(mapped.id, mapped);
    final restored = box.get('T-BN01');
    expect(restored?.effectiveFactoryCode, 'telecom');
  });

  test('FactoryScopeCubit locks single-factory user and allows cross-factory switch', () async {
    final cubit = FactoryScopeCubit();
    const telecomOnly = UserModel(
      id: 'u-t',
      name: 'T Sup',
      email: '9003@energya.local',
      role: UserRole.productionSupervisor,
      factoryCode: 'telecom',
      factoryAccess: ['telecom'],
      scopeLevel: 'machine',
    );
    cubit.syncWithUser(telecomOnly);
    expect(cubit.state, 'telecom');

    const admin = UserModel(
      id: 'u-a',
      name: 'Admin',
      email: 'admin@energya.local',
      role: UserRole.plantManager,
    );
    await cubit.selectFactory('power');
    cubit.syncWithUser(admin);
    expect(cubit.state, 'power');
    await cubit.close();
  });
}
