import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:orning_and_evening_remembrances/core/design/components/components.dart';
import 'package:orning_and_evening_remembrances/core/theme/app_theme.dart';
import 'package:orning_and_evening_remembrances/features/analytics/data/reliability_repository.dart';
import 'package:orning_and_evening_remembrances/features/assets/domain/enums/department_type.dart';
import 'package:orning_and_evening_remembrances/features/assets/domain/enums/machine_status.dart';
import 'package:orning_and_evening_remembrances/features/assets/domain/models/machine_model.dart';
import 'package:orning_and_evening_remembrances/features/assets/domain/repositories/machine_repository.dart';
import 'package:orning_and_evening_remembrances/features/assets/presentation/cubit/machine_cubit.dart';
import 'package:orning_and_evening_remembrances/features/assets/presentation/screens/machine_detail_screen.dart';
import 'package:orning_and_evening_remembrances/features/assets/presentation/screens/plant_overview_screen.dart';
import 'package:orning_and_evening_remembrances/features/auth/domain/enums/user_role.dart';
import 'package:orning_and_evening_remembrances/features/auth/domain/models/user_model.dart';
import 'package:orning_and_evening_remembrances/features/auth/domain/repositories/auth_repository.dart';
import 'package:orning_and_evening_remembrances/features/auth/presentation/cubit/auth_cubit.dart';
import 'package:orning_and_evening_remembrances/features/downtime/domain/models/downtime_log_model.dart';
import 'package:orning_and_evening_remembrances/features/downtime/domain/repositories/downtime_repository.dart';
import 'package:orning_and_evening_remembrances/features/downtime/presentation/cubit/downtime_cubit.dart';
import 'package:orning_and_evening_remembrances/features/work_orders/domain/models/work_order_model.dart';
import 'package:orning_and_evening_remembrances/features/work_orders/domain/repositories/work_order_repository.dart';
import 'package:orning_and_evening_remembrances/features/work_orders/presentation/cubit/work_order_cubit.dart';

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

final _dr01 = MachineModel(
  id: 'DR01',
  code: 'DR01',
  name: 'Copper Drawing Line 01',
  department: DepartmentType.drawing,
  subCategory: 'Rod Breakdown',
  status: MachineStatus.running,
);

const _sampleRel = MachineReliability(
  machineId: 'DR01',
  code: 'DR01',
  failures: 2,
  downtimeMinutes: 70,
  mtbfHours: 48,
  mttrMinutes: 35,
);

Widget _wrapWithUser(UserModel user, Widget child) {
  final authCubit = AuthCubit(_FakeAuthRepo(user))..switchUser(user);
  final machineRepo = _FakeMachineRepo([_dr01]);
  final machineCubit = MachineCubit(machineRepo)..loadMachines();
  final woCubit = WorkOrderCubit(_FakeWorkOrderRepo())..loadWorkOrders();
  final dtCubit = DowntimeCubit(
    downtimeRepository: _FakeDowntimeRepo(),
    machineRepository: machineRepo,
  )..loadDowntimeLogs();

  return MultiBlocProvider(
    providers: [
      BlocProvider.value(value: authCubit),
      BlocProvider.value(value: machineCubit),
      BlocProvider.value(value: woCubit),
      BlocProvider.value(value: dtCubit),
    ],
    child: MaterialApp(
      locale: const Locale('ar'),
      supportedLocales: const [Locale('ar'), Locale('en')],
      localizationsDelegates: const [
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      theme: AppTheme.build(Brightness.light, const Locale('ar')),
      home: child,
    ),
  );
}

void main() {
  testWidgets(
    'technician on MachineDetailScreen does not see report breakdown button',
    (tester) async {
      final tech = UserModel(
        id: 'tech-1',
        name: 'عمرو صلاح',
        email: 'tech@test.local',
        role: UserRole.maintenanceTech,
      );

      await tester.pumpWidget(
        _wrapWithUser(
          tech,
          const MachineDetailScreen(
            machineCode: 'DR01',
            initialReliability: _sampleRel,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('machine_detail_report_btn')), findsNothing);
      expect(find.text('تشغيل بين كل عطلين (90 يوم)'), findsOneWidget);
      expect(find.text('متوسط الإصلاح (90 يوم)'), findsOneWidget);
    },
  );

  testWidgets(
    'operator of another department does not see report breakdown button on MachineDetailScreen',
    (tester) async {
      final otherDeptOperator = UserModel(
        id: 'op-ext',
        name: 'حسني عبد الرحمن',
        email: 'op.ext@test.local',
        role: UserRole.operator,
        department: DepartmentType.extrusion,
      );

      await tester.pumpWidget(
        _wrapWithUser(
          otherDeptOperator,
          const MachineDetailScreen(
            machineCode: 'DR01',
            initialReliability: _sampleRel,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('machine_detail_report_btn')), findsNothing);
    },
  );

  testWidgets(
    'operator of the same department sees report breakdown button on MachineDetailScreen',
    (tester) async {
      final sameDeptOperator = UserModel(
        id: 'op-dr',
        name: 'كريم حسن',
        email: 'op.dr@test.local',
        role: UserRole.operator,
        department: DepartmentType.drawing,
      );

      await tester.pumpWidget(
        _wrapWithUser(
          sameDeptOperator,
          const MachineDetailScreen(
            machineCode: 'DR01',
            initialReliability: _sampleRel,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(
        find.byKey(const Key('machine_detail_report_btn')),
        findsOneWidget,
      );
    },
  );

  testWidgets(
    'tapping a factory machine tile on PlantOverviewScreen opens MachineDetailScreen',
    (tester) async {
      final supervisor = UserModel(
        id: 'sup-1',
        name: 'م. مصطفى علي',
        email: 'sup@test.local',
        role: UserRole.maintenanceSupervisor,
      );

      await tester.pumpWidget(
        _wrapWithUser(supervisor, const PlantOverviewScreen()),
      );
      await tester.pumpAndSettle();

      final tile = find.byKey(const Key('factory_machine_tile_DR01'));
      expect(tile, findsOneWidget);

      await tester.tap(tile);
      await tester.pumpAndSettle();

      expect(find.byType(MachineDetailScreen), findsOneWidget);
      expect(find.text('Copper Drawing Line 01'), findsOneWidget);
    },
  );

  testWidgets(
    'ScreenHeader.compact shows automatic back button on pushed route and omits it on root route',
    (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          locale: const Locale('ar'),
          supportedLocales: const [Locale('ar'), Locale('en')],
          localizationsDelegates: const [
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          theme: AppTheme.build(Brightness.light, const Locale('ar')),
          home: Builder(
            builder: (ctx) => Scaffold(
              body: Column(
                children: [
                  const ScreenHeader.compact(title: 'Root Screen'),
                  TextButton(
                    onPressed: () {
                      Navigator.of(ctx).push(
                        MaterialPageRoute<void>(
                          builder: (_) => const Scaffold(
                            body: ScreenHeader.compact(title: 'Pushed Screen'),
                          ),
                        ),
                      );
                    },
                    child: const Text('Go'),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Root screen: no automatic back button.
      expect(find.byKey(const Key('screen_header_back_btn')), findsNothing);

      // Push a route with ScreenHeader.compact.
      await tester.tap(find.text('Go'));
      await tester.pumpAndSettle();

      expect(find.text('Pushed Screen'), findsOneWidget);
      final backBtn = find.byKey(const Key('screen_header_back_btn'));
      expect(backBtn, findsOneWidget);

      // Tapping back button pops back to root screen.
      await tester.tap(backBtn);
      await tester.pumpAndSettle();
      expect(find.text('Root Screen'), findsOneWidget);
      expect(find.byKey(const Key('screen_header_back_btn')), findsNothing);
    },
  );

  testWidgets(
    'MachineDetailScreen shows not-enough-data caption when MTBF/MTTR are null',
    (tester) async {
      final tech = UserModel(
        id: 'tech-2',
        name: 'فني كهرباء',
        email: 'tech@test.local',
        role: UserRole.maintenanceTechnician,
      );
      const emptyRel = MachineReliability(
        machineId: 'm-dr01',
        code: 'DR01',
        failures: 0,
        downtimeMinutes: 0,
        mtbfHours: null,
        mttrMinutes: null,
      );

      await tester.pumpWidget(
        _wrapWithUser(
          tech,
          const MachineDetailScreen(
            machineCode: 'DR01',
            initialReliability: emptyRel,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('لا توجد بيانات كافية'), findsNWidgets(2));
    },
  );
}
