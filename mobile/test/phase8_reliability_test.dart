import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:orning_and_evening_remembrances/features/analytics/data/reliability_repository.dart';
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
import 'package:orning_and_evening_remembrances/features/auth/presentation/widgets/home/repeat_failure_alert_card.dart';
import 'package:orning_and_evening_remembrances/features/downtime/domain/models/downtime_log_model.dart';
import 'package:orning_and_evening_remembrances/features/downtime/domain/repositories/downtime_repository.dart';
import 'package:orning_and_evening_remembrances/features/downtime/presentation/cubit/downtime_cubit.dart';
import 'package:orning_and_evening_remembrances/features/downtime/presentation/cubit/downtime_state.dart';
import 'package:orning_and_evening_remembrances/features/work_orders/domain/models/work_order_model.dart';
import 'package:orning_and_evening_remembrances/features/work_orders/domain/repositories/work_order_repository.dart';
import 'package:orning_and_evening_remembrances/features/work_orders/presentation/cubit/work_order_cubit.dart';
import 'package:orning_and_evening_remembrances/features/work_orders/presentation/cubit/work_order_state.dart';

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
  test('formatMobileMtbf and formatMobileMttr format values and null em-dash', () {
    expect(formatMobileMtbf(null, isArabic: true), '—');
    expect(formatMobileMtbf(1079.5, isArabic: true), '1079.5 ساعة');
    expect(formatMobileMtbf(1079.5, isArabic: false), '1079.5 h');
    expect(formatMobileMttr(null, isArabic: false), '—');
    expect(formatMobileMttr(30.4, isArabic: true), '30 دقيقة');
    expect(formatMobileMttr(30.4, isArabic: false), '30 min');
  });

  testWidgets('RepeatFailureAlertCard renders alerts and hides when empty', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        locale: Locale('ar'),
        supportedLocales: [Locale('ar'), Locale('en')],
        localizationsDelegates: [
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        home: Scaffold(body: RepeatFailureAlertCard(initialAlerts: [])),
      ),
    );
    expect(find.byKey(const Key('repeat_failure_alert_card')), findsNothing);

    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('ar'),
        supportedLocales: const [Locale('ar'), Locale('en')],
        localizationsDelegates: const [
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        home: Scaffold(
          body: RepeatFailureAlertCard(
            initialAlerts: [
              RepeatFailureAlert(
                machineId: 'm-dr01',
                code: 'DR01',
                name: 'Copper Drawing Line 01',
                department: 'drawing',
                failureCode: 'MECH-BRG',
                failureNameAr: 'تلف رولمان بلي',
                occurrences: 3,
                lastAt: DateTime(2026, 12, 3),
              ),
            ],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('repeat_failure_alert_card')), findsOneWidget);
    expect(find.text('DR01'), findsOneWidget);
    expect(find.textContaining('تلف رولمان بلي'), findsOneWidget);
    expect(find.text('× 3'), findsOneWidget);
  });

  testWidgets('MachineDetailScreen shows MTBF and MTTR tiles', (tester) async {
    const machine = MachineModel(
      id: 'm-dr01',
      code: 'DR01',
      name: 'Copper Drawing Line 01',
      department: DepartmentType.drawing,
      subCategory: 'Drawing',
      status: MachineStatus.running,
    );
    final sup = UserModel(
      id: 'sup-1',
      name: 'Supervisor',
      email: 'sup@test.local',
      role: UserRole.maintenanceSupervisor,
      department: DepartmentType.drawing,
    );

    await tester.pumpWidget(
      MultiBlocProvider(
        providers: [
          BlocProvider<MachineCubit>(
            create: (_) => _StubMachineCubit(const [machine]),
          ),
          BlocProvider<WorkOrderCubit>(create: (_) => _StubWorkOrderCubit()),
          BlocProvider<DowntimeCubit>(
            create: (_) => _StubDowntimeCubit(const [machine]),
          ),
          BlocProvider<AuthCubit>(create: (_) => _StubAuthCubit(sup)),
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
            machineCode: 'DR01',
            initialReliability: MachineReliability(
              machineId: 'm-dr01',
              code: 'DR01',
              failures: 2,
              downtimeMinutes: 60,
              mtbfHours: 1079.5,
              mttrMinutes: 30,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('1079.5 ساعة'), findsOneWidget);
    expect(find.text('30 دقيقة'), findsOneWidget);
    expect(find.text('تشغيل بين كل عطلين (90 يوم)'), findsOneWidget);
    expect(find.text('متوسط الإصلاح (90 يوم)'), findsOneWidget);
  });
}
