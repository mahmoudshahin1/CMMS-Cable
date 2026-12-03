import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:orning_and_evening_remembrances/features/assets/domain/models/machine_model.dart';
import 'package:orning_and_evening_remembrances/features/assets/domain/repositories/machine_repository.dart';
import 'package:orning_and_evening_remembrances/features/assets/presentation/cubit/machine_cubit.dart';
import 'package:orning_and_evening_remembrances/features/auth/domain/enums/user_role.dart';
import 'package:orning_and_evening_remembrances/features/auth/domain/models/user_model.dart';
import 'package:orning_and_evening_remembrances/features/auth/domain/repositories/auth_repository.dart';
import 'package:orning_and_evening_remembrances/features/auth/presentation/cubit/auth_cubit.dart';
import 'package:orning_and_evening_remembrances/features/work_orders/domain/enums/priority.dart';
import 'package:orning_and_evening_remembrances/features/work_orders/domain/enums/work_order_status.dart';
import 'package:orning_and_evening_remembrances/features/work_orders/domain/enums/work_order_type.dart';
import 'package:orning_and_evening_remembrances/features/work_orders/domain/models/spare_part_model.dart';
import 'package:orning_and_evening_remembrances/features/work_orders/domain/models/work_order_model.dart';
import 'package:orning_and_evening_remembrances/features/work_orders/domain/repositories/work_order_repository.dart';
import 'package:orning_and_evening_remembrances/features/work_orders/presentation/cubit/work_order_cubit.dart';
import 'package:orning_and_evening_remembrances/features/work_orders/presentation/screens/work_order_detail_screen.dart';
import 'package:orning_and_evening_remembrances/features/work_orders/presentation/widgets/repair/completion_sheet.dart';
import 'package:orning_and_evening_remembrances/features/work_orders/presentation/widgets/repair/repair_progress.dart';
import 'package:orning_and_evening_remembrances/features/work_orders/presentation/widgets/wo_swipe_gradient_button.dart';

class _FakeAuthRepo implements AuthRepository {
  final UserModel user;
  _FakeAuthRepo(this.user);

  @override
  UserModel? get cachedUser => user;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeWorkOrderRepo implements WorkOrderRepository {
  final List<WorkOrderModel> orders;
  _FakeWorkOrderRepo(this.orders);

  @override
  Future<List<WorkOrderModel>> getAllWorkOrders() async => orders;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeMachineRepo implements MachineRepository {
  @override
  Future<List<MachineModel>> getAllMachines() async => const [];

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

WorkOrderModel _sampleWo({
  String? rootCause,
  String? actionsTaken,
  WorkOrderType type = WorkOrderType.breakdown,
}) {
  return WorkOrderModel(
    id: 'wo-redesign-1',
    title: 'Motor overheating',
    description: 'Bearing temperature above limit',
    machineId: 'DR01',
    type: type,
    priority: Priority.high,
    status: WorkOrderStatus.inProgress,
    createdAt: DateTime.now().subtract(const Duration(minutes: 45)),
    startedAt: DateTime.now().subtract(const Duration(minutes: 30)),
    assignedToTechnicianId: 'tech-1',
    rootCause: rootCause,
    actionsTaken: actionsTaken,
  );
}

void main() {
  group('repairProgress', () {
    test('empty WO reports missing root cause, actions, and failure code when required', () {
      final res = repairProgress(
        _sampleWo(),
        isPreventive: false,
        requireFailureCode: true,
      );
      expect(res.missingKeys, contains('repair_missing_root_cause'));
      expect(res.missingKeys, contains('repair_missing_actions'));
      expect(res.missingKeys, contains('repair_missing_failure_code'));
      expect(res.done, 0);
      expect(res.total, 3);
    });

    test('filled WO reports no missing keys', () {
      final res = repairProgress(
        _sampleWo(rootCause: 'Worn bearing', actionsTaken: 'Replaced 6205'),
        isPreventive: false,
        failureCodeOverride: 'MECH-BRG',
        requireFailureCode: true,
      );
      expect(res.missingKeys, isEmpty);
      expect(res.done, 3);
    });

    test('preventive WO requires checklist completion', () {
      final res = repairProgress(
        _sampleWo(
          rootCause: 'Scheduled PM',
          actionsTaken: 'Inspected all items',
          type: WorkOrderType.preventive,
        ),
        isPreventive: true,
        pmChecklistComplete: false,
      );
      expect(res.missingKeys, ['repair_missing_checklist']);
    });
  });

  testWidgets(
    'in-progress WO has exactly one completion button, no swipe button, and shows missing list on tap',
    (tester) async {
      final tech = UserModel(
        id: 'tech-1',
        name: 'Tech One',
        email: 'tech@test.local',
        role: UserRole.maintenanceTech,
        speciality: 'electrical',
      );
      final wo = _sampleWo();
      final authCubit = AuthCubit(_FakeAuthRepo(tech));
      authCubit.switchUser(tech);
      final woCubit = WorkOrderCubit(_FakeWorkOrderRepo([wo]));
      await woCubit.loadWorkOrders();
      final machineCubit = MachineCubit(_FakeMachineRepo());

      await tester.pumpWidget(
        MultiBlocProvider(
          providers: [
            BlocProvider<AuthCubit>.value(value: authCubit),
            BlocProvider<WorkOrderCubit>.value(value: woCubit),
            BlocProvider<MachineCubit>.value(value: machineCubit),
          ],
          child: MaterialApp(
            locale: const Locale('ar'),
            supportedLocales: const [Locale('ar'), Locale('en')],
            localizationsDelegates: const [
              GlobalMaterialLocalizations.delegate,
              GlobalWidgetsLocalizations.delegate,
              GlobalCupertinoLocalizations.delegate,
            ],
            home: WorkOrderDetailScreen(workOrder: wo),
          ),
        ),
      );
      await tester.pump();

      expect(find.byKey(const Key('cwo_hs_complete_btn')), findsOneWidget);
      expect(find.byType(WoSwipeGradientButton), findsNothing);

      // Tapping finish with empty fields opens the missing-fields sheet
      await tester.tap(find.byKey(const Key('cwo_hs_complete_btn')));
      await tester.pumpAndSettle();

      expect(find.text('أكمل الحقول المطلوبة أولاً'), findsOneWidget);
      expect(find.text('أدخل السبب الجذري'), findsOneWidget);
      expect(find.text('أدخل الإجراءات المتخذة'), findsOneWidget);

      await authCubit.close();
      await woCubit.close();
      await machineCubit.close();
    },
  );

  testWidgets('completion sheet renders one row per consumed part', (tester) async {
    final woWithParts = _sampleWo(
      rootCause: 'تلف رولمان بلي',
      actionsTaken: 'تم استبدال القطع',
    ).copyWith(
      spareParts: const [
        SparePartModel(
          id: 'sp-1',
          partNumber: 'BRG-6205',
          name: 'رولمان بلي 6205-2RS',
          quantityUsed: 1,
        ),
        SparePartModel(
          id: 'sp-2',
          partNumber: 'BRG-6305',
          name: 'رولمان بلي 6305-2RS',
          quantityUsed: 3,
        ),
      ],
    );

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
          body: Builder(
            builder: (ctx) => ElevatedButton(
              onPressed: () => showCompletionSheet(
                ctx,
                workOrder: woWithParts,
                rootCause: 'تلف رولمان بلي',
                actionsTaken: 'تم استبدال القطع',
                initialDowntimeMinutes: 15,
              ),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('completion_part_row_sp-1')), findsOneWidget);
    expect(find.byKey(const Key('completion_part_row_sp-2')), findsOneWidget);
    expect(find.text('BRG-6205'), findsOneWidget);
    expect(find.text('BRG-6305'), findsOneWidget);
    expect(find.text('× 1'), findsOneWidget);
    expect(find.text('× 3'), findsOneWidget);
  });
}
