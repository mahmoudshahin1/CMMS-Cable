import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orning_and_evening_remembrances/core/di/service_locator.dart';
import 'package:orning_and_evening_remembrances/core/theme/app_theme.dart';
import 'package:orning_and_evening_remembrances/features/assets/domain/enums/department_type.dart';
import 'package:orning_and_evening_remembrances/features/assets/domain/enums/machine_status.dart';
import 'package:orning_and_evening_remembrances/features/assets/domain/models/machine_model.dart';
import 'package:orning_and_evening_remembrances/features/assets/domain/repositories/machine_repository.dart';
import 'package:orning_and_evening_remembrances/features/assets/presentation/cubit/machine_cubit.dart';
import 'package:orning_and_evening_remembrances/features/assets/presentation/cubit/machine_state.dart';
import 'package:orning_and_evening_remembrances/features/assets/presentation/screens/qr_machine_scanner_screen.dart';
import 'package:orning_and_evening_remembrances/features/auth/domain/enums/user_role.dart';
import 'package:orning_and_evening_remembrances/features/auth/domain/models/user_model.dart';
import 'package:orning_and_evening_remembrances/features/auth/domain/repositories/auth_repository.dart';
import 'package:orning_and_evening_remembrances/features/auth/presentation/cubit/auth_cubit.dart';
import 'package:orning_and_evening_remembrances/features/auth/presentation/cubit/auth_state.dart';
import 'package:orning_and_evening_remembrances/features/auth/presentation/widgets/home/home_sections.dart';
import 'package:orning_and_evening_remembrances/features/work_orders/domain/enums/priority.dart';
import 'package:orning_and_evening_remembrances/features/work_orders/domain/enums/work_order_status.dart';
import 'package:orning_and_evening_remembrances/features/work_orders/domain/enums/work_order_type.dart';
import 'package:orning_and_evening_remembrances/features/work_orders/domain/logic/my_work_filter.dart';
import 'package:orning_and_evening_remembrances/features/work_orders/domain/models/work_order_model.dart';
import 'package:orning_and_evening_remembrances/features/work_orders/domain/repositories/work_order_repository.dart';
import 'package:orning_and_evening_remembrances/features/work_orders/presentation/cubit/work_order_cubit.dart';
import 'package:orning_and_evening_remembrances/features/work_orders/presentation/screens/create_repair_request_screen.dart';
import 'package:orning_and_evening_remembrances/features/work_orders/presentation/widgets/assign_technician_dialog.dart';

const _tech = UserModel(id: 't1', name: 'Sample Technician', email: '', role: UserRole.maintenanceTech, speciality: 'Electrical');

class _AuthRepo implements AuthRepository {
  final bool offline;
  _AuthRepo({this.offline = false});
  @override
  UserModel? get cachedUser => null;
  @override
  List<UserModel> getLocalUsersByRole(String role, {String? speciality}) => const [];
  @override
  Future<List<UserModel>> getUsersByRole(String role, {String? speciality}) async =>
      offline ? throw Exception('offline') : const [_tech];
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Repo implements WorkOrderRepository, MachineRepository {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Auth extends AuthCubit {
  _Auth(UserModel user) : super(_AuthRepo()) {
    emit(Authenticated(user));
  }
}

const _machine = MachineModel(
    id: 'DR1', code: 'DR1', name: 'Line', department: DepartmentType.drawing, status: MachineStatus.running, subCategory: '');

class _Machines extends MachineCubit {
  _Machines() : super(_Repo()) {
    emit(const MachineLoaded(allMachines: [_machine], filteredMachines: [_machine]));
  }
}

class _Orders extends WorkOrderCubit {
  final bool accepts;
  final List<String> assigned = [];
  _Orders({this.accepts = true}) : super(_Repo());
  @override
  Future<bool> assignTechnician(String workOrderId, String technicianId, String supervisorId,
      {UserModel? caller, String? technicianName}) async {
    assigned.add('$workOrderId>$technicianId');
    return accepts;
  }
}

final _order = WorkOrderModel(
  id: 'w1', title: 'Wire break', description: '', machineId: 'DR1', type: WorkOrderType.breakdown,
  status: WorkOrderStatus.open, priority: Priority.high, createdAt: DateTime.now(),
);

UserModel _user(UserRole role) =>
    UserModel(id: 'me', name: 'Me', email: '', role: role, departmentCode: role == UserRole.operator ? 'drawing' : null);

Widget _app(UserModel user, _Orders orders, Widget home) => MultiBlocProvider(
      providers: [
        BlocProvider<AuthCubit>(create: (_) => _Auth(user)),
        BlocProvider<MachineCubit>(create: (_) => _Machines()),
        BlocProvider<WorkOrderCubit>.value(value: orders),
      ],
      child: MaterialApp(theme: AppTheme.getLightTheme(), home: Scaffold(body: home)),
    );

Widget get _homeRow => HomeWorkOrderList(
    title: 'New', orders: [_order], machineById: const {'DR1': _machine}, tab: MyWorkTab.requests);

void main() {
  tearDown(() async => getIt.reset());

  testWidgets('from the home row, two taps give the work to a technician', (tester) async {
    getIt.registerSingleton<AuthRepository>(_AuthRepo());
    final orders = _Orders();
    await tester.pumpWidget(_app(_user(UserRole.maintenanceSupervisor), orders, _homeRow));
    await tester.tap(find.byKey(const Key('home_assign_w1')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('assign_t1')));
    await tester.pumpAndSettle();
    expect(orders.assigned, ['w1>t1']);
    expect(find.byType(AssignTechnicianDialog), findsNothing);
    expect(find.byType(SnackBar), findsOneWidget);
  });

  testWidgets('a refusal shows no success message', (tester) async {
    getIt.registerSingleton<AuthRepository>(_AuthRepo());
    await tester.pumpWidget(_app(_user(UserRole.maintenanceSupervisor), _Orders(accepts: false), _homeRow));
    await tester.tap(find.byKey(const Key('home_assign_w1')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('assign_t1')));
    await tester.pumpAndSettle();
    expect(find.byType(SnackBar), findsNothing);
  });

  testWidgets('without a connection no invented technicians appear', (tester) async {
    getIt.registerSingleton<AuthRepository>(_AuthRepo(offline: true));
    await tester.pumpWidget(_app(_user(UserRole.maintenanceSupervisor), _Orders(), AssignTechnicianDialog(workOrder: _order)));
    await tester.pumpAndSettle();
    expect(find.textContaining('did not load'), findsOneWidget);
    expect(find.byType(CircleAvatar), findsNothing);
  });

  testWidgets('who may not assign sees no assign button', (tester) async {
    await tester.pumpWidget(_app(_user(UserRole.productionEngineer), _Orders(), _homeRow));
    expect(find.byKey(const Key('home_assign_w1')), findsNothing);
  });

  testWidgets('an operator who scans goes straight to the report', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    await tester.pumpWidget(_app(_user(UserRole.operator), _Orders(), const QrMachineScannerScreen()));
    await tester.enterText(find.byType(TextField), 'dr1');
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(tester.widget<CreateRepairRequestScreen>(find.byType(CreateRepairRequestScreen)).initialMachine?.id, 'DR1');
    debugDefaultTargetPlatformOverride = null;
  });
}
