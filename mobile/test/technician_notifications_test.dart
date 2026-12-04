import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:orning_and_evening_remembrances/features/assets/domain/enums/department_type.dart';
import 'package:orning_and_evening_remembrances/features/assets/domain/enums/machine_status.dart';
import 'package:orning_and_evening_remembrances/features/assets/domain/models/machine_model.dart';
import 'package:orning_and_evening_remembrances/features/assets/domain/repositories/machine_repository.dart';
import 'package:orning_and_evening_remembrances/features/assets/presentation/cubit/machine_cubit.dart';
import 'package:orning_and_evening_remembrances/features/assets/presentation/cubit/machine_state.dart';
import 'package:orning_and_evening_remembrances/features/work_orders/presentation/screens/technician_notifications_screen.dart';
import 'package:orning_and_evening_remembrances/features/auth/domain/enums/user_role.dart';
import 'package:orning_and_evening_remembrances/features/auth/domain/models/user_model.dart';
import 'package:orning_and_evening_remembrances/features/auth/domain/repositories/auth_repository.dart';
import 'package:orning_and_evening_remembrances/features/auth/presentation/cubit/auth_cubit.dart';
import 'package:orning_and_evening_remembrances/features/auth/presentation/cubit/auth_state.dart';
import 'package:orning_and_evening_remembrances/features/downtime/domain/models/downtime_log_model.dart';
import 'package:orning_and_evening_remembrances/features/downtime/domain/repositories/downtime_repository.dart';
import 'package:orning_and_evening_remembrances/features/downtime/presentation/cubit/downtime_cubit.dart';
import 'package:orning_and_evening_remembrances/features/downtime/presentation/cubit/downtime_state.dart';
import 'package:orning_and_evening_remembrances/features/work_orders/domain/models/work_order_model.dart';
import 'package:orning_and_evening_remembrances/features/work_orders/domain/repositories/work_order_repository.dart';
import 'package:orning_and_evening_remembrances/features/work_orders/presentation/cubit/work_order_cubit.dart';
import 'package:orning_and_evening_remembrances/features/work_orders/presentation/cubit/work_order_state.dart';
import 'package:orning_and_evening_remembrances/features/downtime/domain/enums/downtime_category.dart';
import 'package:orning_and_evening_remembrances/features/work_orders/domain/enums/priority.dart';
import 'package:orning_and_evening_remembrances/features/work_orders/domain/enums/work_order_status.dart';
import 'package:orning_and_evening_remembrances/features/work_orders/domain/enums/work_order_type.dart';

class _FakeAuthRepo implements AuthRepository {
  final UserModel user;
  _FakeAuthRepo(this.user);
  @override
  UserModel? get cachedUser => user;
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeMachineRepo implements MachineRepository {
  final List<MachineModel> machines;
  _FakeMachineRepo(this.machines);
  @override
  Future<List<MachineModel>> getAllMachines() async => machines;
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeWorkOrderRepo implements WorkOrderRepository {
  @override
  Future<List<WorkOrderModel>> getAllWorkOrders() async => const [];
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeDowntimeRepo implements DowntimeRepository {
  @override
  Future<List<DowntimeLogModel>> getAllDowntimeLogs() async => const [];
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _StubAuthCubit extends AuthCubit {
  _StubAuthCubit(UserModel user) : super(_FakeAuthRepo(user)) {
    emit(Authenticated(user));
  }
}

class _StubMachineCubit extends MachineCubit {
  _StubMachineCubit(List<MachineModel> machines)
    : super(_FakeMachineRepo(machines)) {
    emit(MachineLoaded(allMachines: machines, filteredMachines: machines));
  }
}

class _StubWorkOrderCubit extends WorkOrderCubit {
  _StubWorkOrderCubit(WorkOrderState s) : super(_FakeWorkOrderRepo()) {
    emit(s);
  }
}

class _StubDowntimeCubit extends DowntimeCubit {
  _StubDowntimeCubit(List<MachineModel> machines, List<DowntimeLogModel> logs)
    : super(
        downtimeRepository: _FakeDowntimeRepo(),
        machineRepository: _FakeMachineRepo(machines),
      ) {
    emit(DowntimeLoaded(allLogs: logs, activeLogs: const []));
  }
}

Widget _app(UserModel user, WorkOrderState state) => MultiBlocProvider(
      providers: [
        BlocProvider<AuthCubit>(create: (_) => _StubAuthCubit(user)),
        BlocProvider<MachineCubit>(create: (_) => _StubMachineCubit(const [])),
        BlocProvider<WorkOrderCubit>(create: (_) => _StubWorkOrderCubit(state)),
        BlocProvider<DowntimeCubit>(
          create: (_) => _StubDowntimeCubit(const [], const []),
        ),
      ],
      child: const MaterialApp(
        locale: Locale('ar'),
        supportedLocales: [Locale('ar'), Locale('en')],
        localizationsDelegates: [
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        home: TechnicianNotificationsScreen(),
      ),
    );

void main() {
  const tech = UserModel(
    id: 'tech-1',
    name: 'Tech',
    email: 't@test.local',
    role: UserRole.maintenanceTech,
    department: DepartmentType.drawing,
  );

  testWidgets('load error shows the error state, not the empty state',
      (tester) async {
    await tester.pumpWidget(
      _app(tech, const WorkOrderError('network down')),
    );
    await tester.pump();
    expect(find.byKey(const Key('tech_notifications_error')), findsOneWidget);
    expect(find.byKey(const Key('tech_notifications_empty')), findsNothing);
  });

  testWidgets('no assigned work shows the empty state', (tester) async {
    await tester.pumpWidget(
      _app(tech,
          const WorkOrderLoaded(allWorkOrders: [], activeWorkOrders: [])),
    );
    await tester.pump();
    expect(find.byKey(const Key('tech_notifications_empty')), findsOneWidget);
  });

  testWidgets('a new assignment gets exactly one accept & start action',
      (tester) async {
    final wo = WorkOrderModel(
      id: 'wo-1',
      title: 'Bearing noise',
      description: '',
      machineId: 'DR01',
      type: WorkOrderType.breakdown,
      status: WorkOrderStatus.assigned,
      priority: Priority.high,
      createdAt: DateTime.now(),
      assignedToTechnicianId: 'tech-1',
    );
    await tester.pumpWidget(
      _app(tech, WorkOrderLoaded(allWorkOrders: [wo], activeWorkOrders: [wo])),
    );
    await tester.pump();
    expect(find.byKey(const Key('tech_notif_accept_wo-1')), findsOneWidget);
    expect(find.text('Bearing noise'), findsOneWidget);
  });
}
