import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:orning_and_evening_remembrances/core/design/components/components.dart';
import 'package:orning_and_evening_remembrances/core/theme/app_theme.dart';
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
import 'package:orning_and_evening_remembrances/features/work_orders/domain/models/work_order_model.dart';
import 'package:orning_and_evening_remembrances/features/work_orders/domain/repositories/work_order_repository.dart';
import 'package:orning_and_evening_remembrances/features/work_orders/presentation/cubit/work_order_cubit.dart';
import 'package:orning_and_evening_remembrances/features/work_orders/presentation/screens/work_order_detail_screen.dart';
import 'package:orning_and_evening_remembrances/features/work_orders/presentation/widgets/interactive_work_order_action_card.dart';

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

Widget _wrapDetail({
  required UserModel user,
  required WorkOrderModel wo,
  double textScale = 1.0,
}) {
  final authCubit = AuthCubit(_FakeAuthRepo(user))..switchUser(user);
  final woCubit = WorkOrderCubit(_FakeWorkOrderRepo([wo]))..loadWorkOrders();
  final machineCubit = MachineCubit(_FakeMachineRepo());

  return MultiBlocProvider(
    providers: [
      BlocProvider.value(value: authCubit),
      BlocProvider.value(value: woCubit),
      BlocProvider.value(value: machineCubit),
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
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(
          textScaler: TextScaler.linear(textScale),
        ),
        child: child!,
      ),
      home: WorkOrderDetailScreen(workOrder: wo),
    ),
  );
}

void main() {
  testWidgets(
    'sticky bar renders full Arabic labels without ellipsis at 360 dp x textScale 1.3 (technician + supervisor review)',
    (tester) async {
      tester.view.physicalSize = const Size(360, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      // 1. Technician in-progress WO
      final tech = UserModel(
        id: 'tech-1',
        name: 'عمرو صلاح',
        email: 'tech@test.local',
        role: UserRole.maintenanceTech,
      );
      final inProgressWo = WorkOrderModel(
        id: 'wo-bar-tech',
        title: 'فصل طلمبة التبريد',
        description: 'توقف مفاجئ',
        machineId: 'DR01',
        type: WorkOrderType.breakdown,
        priority: Priority.critical,
        status: WorkOrderStatus.inProgress,
        createdAt: DateTime.now().subtract(const Duration(hours: 1)),
        startedAt: DateTime.now().subtract(const Duration(minutes: 30)),
        assignedToTechnicianId: 'tech-1',
      );

      await tester.pumpWidget(
        _wrapDetail(user: tech, wo: inProgressWo, textScale: 1.3),
      );
      await tester.pump();

      expect(tester.takeException(), isNull);
      expect(find.byKey(const Key('cwo_pending_parts_btn')), findsOneWidget);
      expect(find.byKey(const Key('cwo_hs_complete_btn')), findsOneWidget);

      final partsText = tester.widget<Text>(find.text('قطع غيار'));
      final finishText = tester.widget<Text>(find.text('إنهاء الإصلاح'));
      expect(partsText.overflow, isNot(TextOverflow.ellipsis));
      expect(finishText.overflow, isNot(TextOverflow.ellipsis));

      // 2. Supervisor review WO
      final supervisor = UserModel(
        id: 'sup-1',
        name: 'م. مصطفى علي',
        email: 'sup@test.local',
        role: UserRole.maintenanceSupervisor,
      );
      final reviewWo = WorkOrderModel(
        id: 'wo-bar-review',
        title: 'فصل طلمبة التبريد',
        description: 'توقف مفاجئ',
        machineId: 'DR01',
        type: WorkOrderType.breakdown,
        priority: Priority.critical,
        status: WorkOrderStatus.verified,
        createdAt: DateTime.now().subtract(const Duration(hours: 2)),
        assignedToTechnicianId: 'tech-1',
        failureCode: 'MECH-BRG',
        rootCause: 'تآكل الرولمان بلي',
        actionsTaken: 'تم استبدال الرولمان بلي',
      );

      await tester.pumpWidget(
        _wrapDetail(user: supervisor, wo: reviewWo, textScale: 1.3),
      );
      await tester.pump();

      expect(tester.takeException(), isNull);
      expect(find.byKey(const Key('review_reject_btn')), findsOneWidget);
      expect(find.byKey(const Key('review_approve_btn')), findsOneWidget);

      final rejectText = tester.widget<Text>(find.text('رفض'));
      final approveText = tester.widget<Text>(find.text('اعتماد وإغلاق'));
      expect(rejectText.overflow, isNot(TextOverflow.ellipsis));
      expect(approveText.overflow, isNot(TextOverflow.ellipsis));
    },
  );

  testWidgets(
    'supervisor viewing OPEN WO sees no failure-code selector or root-cause TextField and assign action lives only in StickyActionBar',
    (tester) async {
      final supervisor = UserModel(
        id: 'sup-1',
        name: 'م. مصطفى علي',
        email: 'sup@test.local',
        role: UserRole.maintenanceSupervisor,
      );
      final openWo = WorkOrderModel(
        id: 'wo-open-1',
        title: 'انزلاق سير الجر',
        description: 'بانتظار الإسناد',
        machineId: 'DR02',
        type: WorkOrderType.corrective,
        priority: Priority.medium,
        status: WorkOrderStatus.open,
        createdAt: DateTime.now().subtract(const Duration(hours: 3)),
      );

      await tester.pumpWidget(_wrapDetail(user: supervisor, wo: openWo));
      await tester.pump();

      expect(tester.takeException(), isNull);
      // No editable repair fields shown to supervisor on an OPEN WO
      expect(find.byKey(const Key('cwo_failure_code_selector')), findsNothing);
      expect(find.byKey(const Key('cwo_root_cause_field')), findsNothing);
      expect(find.byKey(const Key('cwo_actions_taken_field')), findsNothing);

      // Assign button lives ONLY in StickyActionBar, not inside the action card
      expect(
        find.descendant(
          of: find.byType(StickyActionBar),
          matching: find.byKey(const Key('cwo_hs_assign_btn')),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: find.byType(InteractiveWorkOrderActionCard),
          matching: find.byType(AppButton),
        ),
        findsNothing,
      );
    },
  );

  testWidgets(
    'KeyValueRow at 360 dp x textScale 1.3 keeps value >= 45% row width and <= 2 lines with trailing code below',
    (tester) async {
      tester.view.physicalSize = const Size(360, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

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
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(
              textScaler: const TextScaler.linear(1.3),
            ),
            child: child!,
          ),
          home: const Scaffold(
            body: Padding(
              padding: EdgeInsets.all(16),
              child: KeyValueRow(
                icon: Icons.category_outlined,
                label: 'كود العطل',
                value: 'قطع سلك',
                trailing: Text(
                  'PROC-WIREBRK',
                  textDirection: TextDirection.ltr,
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pump();

      expect(tester.takeException(), isNull);

      final rowWidth = tester.getSize(find.byType(KeyValueRow)).width;
      final valueFinder = find.text('قطع سلك');
      final valueRect = tester.getRect(valueFinder);
      final codeRect = tester.getRect(find.text('PROC-WIREBRK'));

      // Value column width is >= 45% of row width (or value isn't squeezed)
      final valueText = tester.widget<Text>(valueFinder);
      final painter = TextPainter(
        text: TextSpan(text: 'قطع سلك', style: valueText.style),
        textDirection: TextDirection.rtl,
        textScaler: const TextScaler.linear(1.3),
      )..layout(maxWidth: valueRect.width);
      expect(painter.computeLineMetrics().length, lessThanOrEqualTo(2));
      expect(
        tester.getSize(find.ancestor(of: valueFinder, matching: find.byType(Column)).first).width,
        greaterThanOrEqualTo(rowWidth * 0.45),
      );
      // Trailing code sits below the value, not beside it
      expect(codeRect.top, greaterThanOrEqualTo(valueRect.bottom - 1));
    },
  );

  testWidgets(
    'RecordRow renders Latin titles with LTR textDirection in RTL Arabic locale',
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
          home: const Scaffold(
            body: RecordRow(
              code: 'DR01',
              title: 'Copper Drawing Line 01',
              subtitle: 'Samir Fawzy (Mechanical)',
              titleMaxLines: 1,
            ),
          ),
        ),
      );
      await tester.pump();

      final titleText = tester.widget<Text>(find.text('Copper Drawing Line 01'));
      final subText = tester.widget<Text>(find.text('Samir Fawzy (Mechanical)'));
      expect(titleText.textDirection, TextDirection.ltr);
      expect(subText.textDirection, TextDirection.ltr);
    },
  );
}
