import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orning_and_evening_remembrances/core/config/app_config.dart';

import 'package:orning_and_evening_remembrances/features/auth/domain/enums/user_role.dart';
import 'package:orning_and_evening_remembrances/features/auth/domain/models/user_model.dart';
import 'package:orning_and_evening_remembrances/features/work_orders/data/datasources/work_order_outbox_factory.dart';
import 'package:orning_and_evening_remembrances/features/work_orders/domain/enums/priority.dart';
import 'package:orning_and_evening_remembrances/features/work_orders/domain/enums/work_order_status.dart';
import 'package:orning_and_evening_remembrances/features/work_orders/domain/enums/work_order_type.dart';
import 'package:orning_and_evening_remembrances/features/work_orders/domain/logic/work_order_handshake_mutator.dart';
import 'package:orning_and_evening_remembrances/features/work_orders/domain/logic/work_order_state_machine.dart';
import 'package:orning_and_evening_remembrances/features/work_orders/domain/models/work_order_model.dart';
import 'package:orning_and_evening_remembrances/features/work_orders/presentation/widgets/handshake/action_card_supervisor_review_section.dart';

WorkOrderModel _wo({
  WorkOrderStatus status = WorkOrderStatus.inProgress,
  WorkOrderType type = WorkOrderType.breakdown,
  String? assigneeId = 'tech-1',
}) {
  return WorkOrderModel(
    id: 'wo-p3-1',
    title: 'Bearing failure',
    description: 'High vibration',
    machineId: 'DR01',
    type: type,
    status: status,
    priority: Priority.critical,
    createdAt: DateTime.now().subtract(const Duration(minutes: 40)),
    startedAt: DateTime.now().subtract(const Duration(minutes: 30)),
    assignedToTechnicianId: assigneeId,
    failureCode: 'MECH-BRG',
    rootCause: 'Worn 6205 bearing',
    downtimeMinutes: 35,
  );
}

const _tech = UserModel(
  id: 'tech-1',
  name: 'Tech One',
  email: 'tech1@test.local',
  role: UserRole.maintenanceTech,
);

const _supervisor = UserModel(
  id: 'sup-1',
  name: 'Maint Supervisor',
  email: 'sup1@test.local',
  role: UserRole.maintenanceSupervisor,
);

void main() {
  test('a breakdown is finished with its cause alone, and what was not written stays empty', () {
    final done = WorkOrderHandshakeMutator.applyComplete(
      _wo(),
      rootCause: 'Worn bearing',
      actionsTaken: '',
      caller: _tech,
    );
    expect(done.status, WorkOrderStatus.completed);
    expect(done.actionsTaken, isNull);
  });

  test('the failure code is asked when the admin turns it on', () {
    AppConfig.instance.setForTest({
      'permissions': ['order_execute'],
      'settings': {'order_flow': '{"require_failure_code":true}'},
    });
    addTearDown(() => AppConfig.instance.setForTest(null));
    expect(
      () => WorkOrderHandshakeMutator.applyComplete(
        _wo(),
        rootCause: 'Worn bearing',
        actionsTaken: 'Replaced',
        failureCode: null,
        caller: _tech,
      ),
      throwsA(isA<ArgumentError>()),
    );
  });

  test('set_pending_parts transitions to pendingParts and produces correct outbox op', () {
    final wo = _wo();
    final updated = WorkOrderHandshakeMutator.applySetPendingParts(
      wo,
      'Waiting for bearing 6205',
      _tech,
    );
    expect(updated.status, WorkOrderStatus.pendingParts);

    final cmd = WorkOrderOutboxFactory.setPendingParts(
      updated,
      note: 'Waiting for bearing 6205',
    );
    expect(cmd.commandType, 'set_pending_parts');
    expect(cmd.payload['note'], 'Waiting for bearing 6205');
  });

  test('state machine allows reject transitions (completed/verified -> inProgress)', () {
    expect(
      WorkOrderStateMachine.canTransition(
        WorkOrderStatus.completed,
        WorkOrderStatus.inProgress,
      ),
      isTrue,
    );
    expect(
      WorkOrderStateMachine.canTransition(
        WorkOrderStatus.verified,
        WorkOrderStatus.inProgress,
      ),
      isTrue,
    );
  });

  testWidgets('supervisor review section is hidden when current user is the assignee', (tester) async {
    final selfAssignedSup = const UserModel(
      id: 'sup-1',
      name: 'Self Supervisor',
      email: 'sup1@test.local',
      role: UserRole.maintenanceSupervisor,
    );
    final wo = _wo(status: WorkOrderStatus.completed, assigneeId: 'sup-1');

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
          body: ActionCardSupervisorReviewSection(
            workOrder: wo,
            currentUser: selfAssignedSup,
            isProcessing: false,
            onApproveAndClose: () {},
            onReject: (_) {},
          ),
        ),
      ),
    );

    expect(find.byKey(const Key('supervisor_review_section')), findsNothing);
    expect(find.byKey(const Key('review_approve_btn')), findsNothing);
    expect(find.byKey(const Key('review_reject_btn')), findsNothing);
  });

  testWidgets('supervisor review section shows approve and reject buttons for non-assignee supervisor', (tester) async {
    final wo = _wo(status: WorkOrderStatus.completed, assigneeId: 'tech-1');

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
          body: ActionCardSupervisorReviewSection(
            workOrder: wo,
            currentUser: _supervisor,
            isProcessing: false,
            onApproveAndClose: () {},
            onReject: (_) {},
          ),
        ),
      ),
    );

    expect(find.byKey(const Key('supervisor_review_section')), findsOneWidget);
    expect(find.byKey(const Key('review_approve_btn')), findsOneWidget);
    expect(find.byKey(const Key('review_reject_btn')), findsOneWidget);
    expect(find.text('MECH-BRG'), findsOneWidget);
  });
}
