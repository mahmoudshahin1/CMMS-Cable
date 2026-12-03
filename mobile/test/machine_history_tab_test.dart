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
import 'package:orning_and_evening_remembrances/features/assets/presentation/screens/machine_detail_screen.dart';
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
import 'package:orning_and_evening_remembrances/features/analytics/data/reliability_repository.dart';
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
  _StubWorkOrderCubit(List<WorkOrderModel> wos) : super(_FakeWorkOrderRepo()) {
    emit(WorkOrderLoaded(allWorkOrders: wos, activeWorkOrders: wos));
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

void main() {
  testWidgets('الأعطال tab lists breakdown WOs + standalone downtime logs (3 rows)',
      (tester) async {
    const user = UserModel(
      id: 'sup-1',
      name: 'Supervisor',
      email: 'sup@test.local',
      role: UserRole.maintenanceSupervisor,
      department: DepartmentType.drawing,
    );
    const machine = MachineModel(
      id: 'm-dr02',
      code: 'DR02',
      name: 'Copper Drawing Line 02',
      department: DepartmentType.drawing,
      status: MachineStatus.running,
      subCategory: 'drawing',
    );
    final t0 = DateTime.now().subtract(const Duration(days: 3));
    WorkOrderModel wo(String id, WorkOrderType type, DateTime at) =>
        WorkOrderModel(
          id: id,
          title: 'WO $id',
          description: '',
          machineId: 'm-dr02',
          type: type,
          status: WorkOrderStatus.completed,
          priority: Priority.high,
          createdAt: at,
          failureCode: 'MECH-BRG',
          downtimeMinutes: 40,
        );
    final wos = [
      wo('a', WorkOrderType.breakdown, t0),
      wo('b', WorkOrderType.breakdown, t0.add(const Duration(days: 1))),
      wo('pm', WorkOrderType.preventive, t0.add(const Duration(days: 2))),
    ];
    final logs = [
      DowntimeLogModel(
        id: 'stop1',
        machineId: 'm-dr02',
        reportedById: 'op',
        startTime: t0.add(const Duration(hours: 5)),
        endTime: t0.add(const Duration(hours: 6)),
        category: DowntimeCategory.mechanicalBreakdown,
        reason: '',
      ),
    ];

    await tester.pumpWidget(
      MultiBlocProvider(
        providers: [
          BlocProvider<AuthCubit>(create: (_) => _StubAuthCubit(user)),
          BlocProvider<MachineCubit>(create: (_) => _StubMachineCubit([machine])),
          BlocProvider<WorkOrderCubit>(create: (_) => _StubWorkOrderCubit(wos)),
          BlocProvider<DowntimeCubit>(
            create: (_) => _StubDowntimeCubit([machine], logs),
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
          home: MachineDetailScreen(
            machineCode: 'DR02',
            initialReliability: MachineReliability(
              machineId: 'm-dr02',
              code: 'DR02',
              failures: 2,
              downtimeMinutes: 80,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('machine_history_row_a')), findsOneWidget);
    expect(find.byKey(const Key('machine_history_row_b')), findsOneWidget);
    expect(find.byKey(const Key('machine_history_row_stop1')), findsOneWidget);
    expect(find.byKey(const Key('machine_history_row_pm')), findsNothing);
    expect(find.textContaining('(3)'), findsWidgets);
  });
}
