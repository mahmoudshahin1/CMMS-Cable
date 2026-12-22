import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orning_and_evening_remembrances/core/config/app_config.dart';
import 'package:orning_and_evening_remembrances/core/design/components/components.dart';
import 'package:orning_and_evening_remembrances/core/scope/factory_scope_cubit.dart';
import 'package:orning_and_evening_remembrances/core/scope/person_scope.dart';
import 'package:orning_and_evening_remembrances/core/theme/app_theme.dart';
import 'package:orning_and_evening_remembrances/features/assets/data/datasources/machine_remote_mapper.dart';
import 'package:orning_and_evening_remembrances/features/assets/domain/models/machine_model.dart';
import 'package:orning_and_evening_remembrances/features/assets/domain/repositories/machine_repository.dart';
import 'package:orning_and_evening_remembrances/features/assets/presentation/cubit/machine_cubit.dart';
import 'package:orning_and_evening_remembrances/features/assets/presentation/cubit/machine_state.dart';
import 'package:orning_and_evening_remembrances/features/assets/presentation/screens/machine_list_screen.dart';
import 'package:orning_and_evening_remembrances/features/assets/presentation/widgets/scanner/scanned_machine_actions.dart';
import 'package:orning_and_evening_remembrances/features/auth/domain/enums/user_role.dart';
import 'package:orning_and_evening_remembrances/features/auth/domain/models/user_model.dart';
import 'package:orning_and_evening_remembrances/features/auth/domain/repositories/auth_repository.dart';
import 'package:orning_and_evening_remembrances/features/auth/presentation/cubit/auth_cubit.dart';
import 'package:orning_and_evening_remembrances/features/auth/presentation/cubit/auth_state.dart';
import 'package:orning_and_evening_remembrances/features/auth/presentation/screens/engineer_home_screen.dart';
import 'package:orning_and_evening_remembrances/features/auth/presentation/screens/operator_home_screen.dart';
import 'package:orning_and_evening_remembrances/features/auth/presentation/screens/production_supervisor_home_screen.dart';
import 'package:orning_and_evening_remembrances/features/auth/presentation/screens/supervisor_home_screen.dart';
import 'package:orning_and_evening_remembrances/features/auth/presentation/screens/technician_home_screen.dart';
import 'package:orning_and_evening_remembrances/features/work_orders/domain/enums/priority.dart';
import 'package:orning_and_evening_remembrances/features/work_orders/domain/enums/work_order_status.dart';
import 'package:orning_and_evening_remembrances/features/work_orders/domain/enums/work_order_type.dart';
import 'package:orning_and_evening_remembrances/features/work_orders/domain/logic/order_rights.dart';
import 'package:orning_and_evening_remembrances/features/work_orders/domain/logic/work_order_security_guard.dart';
import 'package:orning_and_evening_remembrances/features/work_orders/domain/models/work_order_model.dart';
import 'package:orning_and_evening_remembrances/features/work_orders/domain/repositories/work_order_repository.dart';
import 'package:orning_and_evening_remembrances/features/work_orders/presentation/cubit/work_order_cubit.dart';
import 'package:orning_and_evening_remembrances/features/work_orders/presentation/cubit/work_order_state.dart';
import 'package:orning_and_evening_remembrances/features/work_orders/presentation/widgets/global_open_forms_strip.dart';
import 'package:orning_and_evening_remembrances/features/work_orders/presentation/widgets/work_order_list_card.dart';

class _AuthRepo implements AuthRepository {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _MachineRepo implements MachineRepository {
  @override
  Future<List<MachineModel>> getAllMachines() async => _machines;
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _OrderRepo implements WorkOrderRepository {
  @override
  Future<List<WorkOrderModel>> getAllWorkOrders() async => _orders;
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Auth extends AuthCubit {
  _Auth(UserModel user) : super(_AuthRepo()) {
    emit(Authenticated(user));
  }
}

class _Machines extends MachineCubit {
  _Machines() : super(_MachineRepo()) {
    emit(MachineLoaded(allMachines: _machines, filteredMachines: _machines));
  }
}

class _Orders extends WorkOrderCubit {
  _Orders() : super(_OrderRepo()) {
    emit(WorkOrderLoaded(allWorkOrders: _orders, activeWorkOrders: _orders));
  }
  @override
  Future<void> loadWorkOrders({bool silent = false}) async {}
}

MachineModel _machine(String id, String department, String factory, [String status = 'running']) =>
    MachineRemoteMapper.fromSupabaseRow(
        {'id': id, 'code': id, 'name': 'Line $id', 'department': department, 'factory_code': factory, 'status': status});

final _machines = [
  _machine('BN1', 'tel_bunching', 'telecom', 'underRepair'),
  _machine('SH1', 'tel_sheathing', 'telecom'),
  _machine('DR1', 'drawing', 'power', 'downtimeMaintenance'),
  _machine('ST1', 'stranding', 'power'),
];

WorkOrderModel _order(String id, String machine, WorkOrderStatus status,
        {String? tech, WorkOrderType type = WorkOrderType.breakdown}) =>
    WorkOrderModel(
      id: id,
      title: 'fault $id',
      description: '',
      machineId: machine,
      type: type,
      status: status,
      priority: Priority.high,
      createdAt: DateTime.now().subtract(const Duration(hours: 1)),
      assignedToTechnicianId: tech,
    );

final _orders = [
  _order('b1', 'BN1', WorkOrderStatus.open),
  _order('b2', 'BN1', WorkOrderStatus.inProgress, tech: 't'),
  _order('b3', 'BN1', WorkOrderStatus.completed, tech: 't'),
  _order('b4', 'BN1', WorkOrderStatus.verifiedClosed, tech: 't'),
  _order('s1', 'SH1', WorkOrderStatus.open),
  _order('d1', 'DR1', WorkOrderStatus.open),
  _order('d2', 'DR1', WorkOrderStatus.assigned, tech: 't'),
  _order('d3', 'DR1', WorkOrderStatus.verified, tech: 'x'),
  _order('p1', 'ST1', WorkOrderStatus.open, type: WorkOrderType.preventive),
];

UserModel _user(UserRole role, {String? department, List<String> extra = const [], List<String> factories = const [], String id = 'u'}) =>
    UserModel(
      id: id,
      name: 'Person',
      email: 'p@test.local',
      role: role,
      departmentCode: department,
      extraDepartmentCodes: extra,
      factoryAccess: factories,
      factoryCode: factories.isEmpty ? null : factories.first,
    );

Future<void> _pump(WidgetTester tester, UserModel user, Widget home, {String factory = 'all'}) async {
  tester.view.physicalSize = const Size(900, 4200);
  tester.view.devicePixelRatio = 2;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(MultiBlocProvider(
    key: UniqueKey(),
    providers: [
      BlocProvider<AuthCubit>(create: (_) => _Auth(user)),
      BlocProvider<MachineCubit>(create: (_) => _Machines()),
      BlocProvider<WorkOrderCubit>(create: (_) => _Orders()),
      BlocProvider<FactoryScopeCubit>(create: (_) => FactoryScopeCubit()..emit(factory)),
    ],
    child: MaterialApp(theme: AppTheme.getLightTheme(), home: home),
  ));
  await tester.pump(const Duration(seconds: 1));
}

/// Opens [tile] and compares its number with the rows of the page behind it.
Future<int> _check(WidgetTester tester, Finder tile, {bool machines = false}) async {
  final count = int.parse(tester.widget<StatTile>(tile).value);
  await tester.tap(tile);
  await tester.pump();
  await tester.pump(const Duration(seconds: 1));
  final rows = machines
      ? find.descendant(of: find.byType(MachineListScreen), matching: find.byType(RecordRow))
      : find.byType(WorkOrderListCard);
  expect(rows, findsNWidgets(count), reason: '$tile');
  Navigator.of(tester.element(find.byType(Scaffold).last)).pop();
  await tester.pump();
  await tester.pump(const Duration(seconds: 1));
  return count;
}

Finder _tile(String label) => find.byWidgetPredicate((w) => w is StatTile && w.label == label);

void main() {
  tearDown(() => AppConfig.instance.setForTest(null));

  group('telecom departments', () {
    final bunching = _machines[0], sheathing = _machines[1], drawing = _machines[2], stranding = _machines[3];
    final supervisor = _user(UserRole.productionSupervisor, department: 'tel_bunching', factories: ['telecom']);

    test('are compared by code, never by the closest old name', () {
      expect(supervisor.ownsDepartmentCode(bunching.effectiveDepartmentCode), isTrue);
      for (final other in [sheathing, drawing, stranding]) {
        expect(supervisor.canActOnMachine(other), isFalse, reason: other.code);
      }
      final both = _user(UserRole.productionSupervisor, department: 'tel_sheathing', extra: ['tel_bunching'], factories: ['telecom']);
      expect(both.allDepartmentCodes, ['tel_sheathing', 'tel_bunching']);
      expect(both.ownsDepartmentCode('stranding'), isFalse);
    });

    test('decide who tries and closes a repair', () {
      final done = _order('x', 'BN1', WorkOrderStatus.completed), tested = _order('x', 'BN1', WorkOrderStatus.verified);
      expect(canConfirmTest(done, supervisor, bunching), isTrue);
      expect(canConfirmTest(done, supervisor, drawing), isFalse);
      expect(canReviewOrder(tested, supervisor, bunching), isTrue);
      expect(canReviewOrder(tested, supervisor, stranding), isFalse);
      expect(() => WorkOrderSecurityGuard.validateConfirmTestRun(supervisor, bunching), returnsNormally);
      expect(() => WorkOrderSecurityGuard.validateConfirmTestRun(supervisor, drawing), throwsA(anything));
      expect(() => WorkOrderSecurityGuard.validateReopen(supervisor, bunching), returnsNormally);
    });

    testWidgets('fill the open pill', (tester) async {
      await _pump(tester, supervisor, const Scaffold(body: GlobalOpenFormsStrip()));
      expect(find.text('Active (2)'), findsOneWidget);
    });

    test('fill the machine list and the lead scope', () {
      expect(ProductionSupervisorHomeScreen.myMachines(supervisor, _machines).map((m) => m.id), ['BN1']);
      final byId = {for (final m in _machines) m.id: m};
      // A department the old list does not know still locks its supervisor in.
      final sheath = _user(UserRole.productionSupervisor, department: 'tel_sheathing', factories: ['telecom']);
      expect(PersonScope(user: sheath).orders(_orders, byId).map((w) => w.id), ['s1']);
      expect(PersonScope(user: sheath, showOther: true).orders(_orders, byId).length, 5);
    });
  });

  group('what the admin allows', () {
    test('a preventive order is closed without a machine test', () {
      AppConfig.instance.setForTest({
        'permissions': ['order_close', 'order_test'],
        'settings': {'order_flow': '{"test_run":"required"}'},
      });
      final lead = _user(UserRole.maintenanceSupervisor);
      final pm = _order('p', 'ST1', WorkOrderStatus.completed, type: WorkOrderType.preventive);
      expect(canReviewOrder(pm, lead, _machines[3]), isTrue);
      expect(canReviewOrder(_order('b', 'ST1', WorkOrderStatus.completed), lead, _machines[3]), isFalse);
      expect(canConfirmTest(pm, _user(UserRole.productionEngineer, department: 'stranding'), _machines[3]), isFalse);
    });

    testWidgets('no reporting button without the permission', (tester) async {
      final operator = _user(UserRole.operator, department: 'drawing');
      expect(canReportMachineBreakdown(operator, _machines[2]), isTrue);
      AppConfig.instance.setForTest({'permissions': <String>[]});
      expect(canReportMachineBreakdown(operator, _machines[2]), isFalse);
      await _pump(tester, operator, const OperatorHomeScreen());
      expect(find.byKey(const Key('operator_home_report_btn')), findsNothing);
      expect(find.byKey(const Key('operator_home_qr_btn')), findsOneWidget);
    });
  });

  testWidgets('operator: every number equals the list it opens', (tester) async {
    await _pump(tester, _user(UserRole.operator, department: 'tel_bunching', factories: ['telecom']), const OperatorHomeScreen());
    expect(await _check(tester, _tile('Open reports')), 3);
    expect(await _check(tester, _tile('Running'), machines: true), 0);
    expect(await _check(tester, _tile('Stopped'), machines: true), 1);
  });

  testWidgets('technician: every number equals the list it opens', (tester) async {
    await _pump(tester, _user(UserRole.maintenanceTech, id: 't'), const TechnicianHomeScreen());
    expect(await _check(tester, find.byKey(const Key('tech_stat_work_orders'))), 2);
    expect(await _check(tester, find.byKey(const Key('tech_stat_requests'))), 1);
    expect(await _check(tester, find.byKey(const Key('tech_stat_down_machines')), machines: true), 2);
  });

  testWidgets('leads: the chosen factory and the own departments count the same in both places', (tester) async {
    Future<List<int>> stages() async =>
        [for (final s in ['requests', 'active', 'review', 'overdue']) await _check(tester, find.byKey(Key('stage_$s')))];

    await _pump(tester, _user(UserRole.maintenanceSupervisor), const SupervisorHomeScreen());
    expect(await stages(), [3, 2, 2, 0]);
    await _pump(tester, _user(UserRole.maintenanceSupervisor), const SupervisorHomeScreen(), factory: 'telecom');
    expect(await stages(), [2, 1, 1, 0]);
    await _pump(tester, _user(UserRole.maintenanceEngineer, department: 'tel_bunching'), const EngineerHomeScreen());
    expect(await stages(), [1, 1, 1, 0]);
    expect(await _check(tester, find.byKey(const Key('home_stopped_tile')), machines: true), 1);
  });
}
