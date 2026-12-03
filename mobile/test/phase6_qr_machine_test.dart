import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:orning_and_evening_remembrances/features/assets/domain/enums/department_type.dart';
import 'package:orning_and_evening_remembrances/features/assets/domain/enums/machine_status.dart';
import 'package:orning_and_evening_remembrances/features/assets/domain/models/machine_model.dart';
import 'package:orning_and_evening_remembrances/features/assets/domain/qr_payload.dart';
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
import 'package:orning_and_evening_remembrances/features/work_orders/presentation/screens/create_repair_request_screen.dart';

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
  _StubWorkOrderCubit() : super(_FakeWorkOrderRepo()) {
    emit(const WorkOrderLoaded(allWorkOrders: [], activeWorkOrders: []));
  }
}

class _StubDowntimeCubit extends DowntimeCubit {
  _StubDowntimeCubit(List<MachineModel> machines)
    : super(
        downtimeRepository: _FakeDowntimeRepo(),
        machineRepository: _FakeMachineRepo(machines),
      ) {
    emit(const DowntimeLoaded(allLogs: [], activeLogs: []));
  }
}

void main() {
  test('parseMachineQr parses CMMS:MACHINE:<code>, bare codes, and rejects garbage', () {
    expect(parseMachineQr('CMMS:MACHINE:DR01'), 'DR01');
    expect(parseMachineQr('cmms:machine:EX-02'), 'EX-02');
    expect(parseMachineQr('DR01'), 'DR01');
    expect(parseMachineQr('  CCV01  '), 'CCV01');
    expect(parseMachineQr(''), isNull);
    expect(parseMachineQr('CMMS:MACHINE:'), isNull);
    expect(parseMachineQr('https://example.com/DR01'), isNull);
    expect(parseMachineQr('hello world!'), isNull);
  });

  testWidgets(
    'MachineDetailScreen report button opens CreateRepairRequestScreen with machine preselected',
    (tester) async {
      const user = UserModel(
        id: 'op-1',
        name: 'Operator',
        email: 'op@test.local',
        role: UserRole.operator,
        department: DepartmentType.drawing,
      );
      const machine = MachineModel(
        id: 'm-dr01',
        code: 'DR01',
        name: 'Copper Drawing Line 01',
        department: DepartmentType.drawing,
        status: MachineStatus.running,
        subCategory: 'drawing',
      );

      await tester.pumpWidget(
        MultiBlocProvider(
          providers: [
            BlocProvider<AuthCubit>(create: (_) => _StubAuthCubit(user)),
            BlocProvider<MachineCubit>(
              create: (_) => _StubMachineCubit([machine]),
            ),
            BlocProvider<WorkOrderCubit>(create: (_) => _StubWorkOrderCubit()),
            BlocProvider<DowntimeCubit>(
              create: (_) => _StubDowntimeCubit([machine]),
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
            home: MachineDetailScreen(machineCode: 'DR01'),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('DR01'), findsOneWidget);
      expect(find.byKey(const Key('machine_detail_report_btn')), findsOneWidget);

      await tester.tap(find.byKey(const Key('machine_detail_report_btn')));
      await tester.pumpAndSettle();

      final createScreen = tester.widget<CreateRepairRequestScreen>(
        find.byType(CreateRepairRequestScreen),
      );
      expect(createScreen.initialMachine?.code, 'DR01');
    },
  );
}
