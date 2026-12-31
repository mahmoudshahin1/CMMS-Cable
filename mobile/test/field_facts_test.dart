import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orning_and_evening_remembrances/core/config/app_config.dart';
import 'package:orning_and_evening_remembrances/features/shift/shift_repository.dart';
import 'package:orning_and_evening_remembrances/features/work_orders/data/datasources/work_order_remote_mapper.dart';
import 'package:orning_and_evening_remembrances/features/work_orders/data/field_service.dart';
import 'package:orning_and_evening_remembrances/features/work_orders/domain/enums/priority.dart';
import 'package:orning_and_evening_remembrances/features/work_orders/domain/enums/work_order_status.dart';
import 'package:orning_and_evening_remembrances/features/work_orders/domain/enums/work_order_type.dart';
import 'package:orning_and_evening_remembrances/features/work_orders/domain/field_facts.dart';
import 'package:orning_and_evening_remembrances/features/work_orders/domain/models/work_order_model.dart';
import 'package:orning_and_evening_remembrances/features/work_orders/presentation/widgets/live_downtime_counter_widget.dart';
import 'package:orning_and_evening_remembrances/features/work_orders/presentation/widgets/repair/pending_parts_sheet.dart';
import 'package:orning_and_evening_remembrances/features/work_orders/presentation/widgets/work_order_field_card.dart';

class _Service extends FieldService {
  final List<String> calls = [];
  @override
  Future<void> setRunning(String workOrderId, int? percent, {String note = ''}) async => calls.add('run $percent $note');
  @override
  Future<void> setKind(String workOrderId, String kind) async => calls.add('kind $kind');
  @override
  Future<void> setHelpers(String workOrderId, List<String> users) async => calls.add('helpers ${users.join(',')}');
  @override
  Future<List<String>> helpers(String workOrderId) async => const [];
  @override
  Future<List<TechnicianLoad>> technicians() async => const [
        TechnicianLoad(id: 'w', name: 'فني لحام', specialty: 'welding'),
        TechnicianLoad(id: 'm', name: 'فني ميكانيكا', specialty: 'mechanical', orders: 1, workingOn: 'DR01-016'),
      ];
}

WorkOrderModel _order({WorkOrderStatus status = WorkOrderStatus.inProgress, int? percent, String? hold}) => WorkOrderModel(
      id: 'o', title: 't', description: '', machineId: 'DR01', type: WorkOrderType.breakdown, status: status,
      priority: Priority.high, createdAt: DateTime(2026, 12, 23), runningPercent: percent, holdReason: hold,
    );

Future<void> _pump(WidgetTester tester, Widget child) async {
  tester.view.physicalSize = const Size(1080, 2400);
  tester.view.devicePixelRatio = 2.6;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(MaterialApp(
    locale: const Locale('ar'),
    supportedLocales: const [Locale('ar'), Locale('en')],
    localizationsDelegates: GlobalMaterialLocalizations.delegates,
    home: Scaffold(body: SingleChildScrollView(child: child)),
  ));
  await tester.pumpAndSettle();
}

void main() {
  void allow(List<String> permissions) {
    AppConfig.instance.setForTest({'permissions': permissions});
    addTearDown(() => AppConfig.instance.setForTest(null));
  }

  testWidgets('a lead says the machine runs at half', (tester) async {
    allow(['order_assign']);
    final service = _Service();
    var changed = 0;
    await _pump(tester, WorkOrderFieldCard(workOrder: _order(), canRun: false, service: service, onChanged: () => changed++));
    expect(find.text('الماكينة واقفة'), findsOneWidget);
    expect(find.text('نوع الشغل'), findsNothing);
    expect(find.byKey(const Key('field_kind_repair')), findsNothing);
    await tester.tap(find.byKey(const Key('field_partial_btn')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('percent_field')), '٠');
    await tester.pump();
    expect(find.text('رقم من 1 لـ 99'), findsOneWidget);
    await tester.tap(find.byKey(const Key('percent_50')));
    await tester.pump();
    await tester.tap(find.byKey(const Key('percent_save')));
    await tester.pumpAndSettle();
    expect(service.calls, ['run 50 ']);
    expect(changed, 1);
  });

  testWidgets('a machine in part can stop again, and says what it waits for', (tester) async {
    allow(['order_assign']);
    final service = _Service();
    await _pump(tester, WorkOrderFieldCard(workOrder: _order(status: WorkOrderStatus.pendingParts, percent: 50, hold: 'material'), canRun: true, service: service, onChanged: () {}));
    expect(find.text('نقص خامة عند التصنيع'), findsOneWidget);
    expect(find.text(partialLabel(50, isAr: true)), findsOneWidget);
    await tester.tap(find.byKey(const Key('field_stopped_btn')));
    await tester.pumpAndSettle();
    expect(service.calls, ['run null ']);
  });

  testWidgets('who helps is chosen knowing who is busy', (tester) async {
    allow(['order_assign']);
    final service = _Service();
    await _pump(tester, WorkOrderFieldCard(workOrder: _order(), canRun: false, service: service, onChanged: () {}));
    await tester.tap(find.byKey(const Key('field_helpers_btn')));
    await tester.pumpAndSettle();
    expect(find.text('لحام · فاضي'), findsOneWidget);
    expect(find.text('ميكانيكا · مشغول على DR01-016'), findsOneWidget);
    await tester.tap(find.byKey(const Key('helper_w')));
    await tester.pump();
    await tester.tap(find.byKey(const Key('helpers_save')));
    await tester.pumpAndSettle();
    expect(service.calls, ['helpers w']);
  });

  testWidgets('a machine that runs in part is not counted as stopped', (tester) async {
    await _pump(tester, LiveDowntimeCounterWidget.fromWorkOrder(_order(percent: 50)));
    expect(find.textContaining('متوقف'), findsNothing);
  });

  testWidgets('after it stops again the count starts from that stop', (tester) async {
    final order = _order().copyWith(createdAt: DateTime.now().subtract(const Duration(hours: 5)), downSince: DateTime.now().subtract(const Duration(minutes: 3)));
    await _pump(tester, LiveDowntimeCounterWidget.fromWorkOrder(order));
    expect(find.textContaining('3 د'), findsOneWidget);
    expect(find.textContaining('5 س'), findsNothing);
  });

  testWidgets('who neither leads nor works on it only reads', (tester) async {
    allow([]);
    await _pump(tester, WorkOrderFieldCard(workOrder: _order(percent: 50), canRun: false, service: _Service(), onChanged: () {}));
    expect(find.text(partialLabel(50, isAr: true)), findsOneWidget);
    expect(find.byKey(const Key('field_partial_btn')), findsNothing);
    expect(find.byKey(const Key('field_kind_welding')), findsNothing);
  });

  testWidgets('the reason alone puts the work on hold', (tester) async {
    HoldAnswer? answer;
    await _pump(tester, Builder(builder: (context) => TextButton(onPressed: () async => answer = await showPendingPartsSheet(context), child: const Text('open'))));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('hold_making')));
    await tester.pump();
    expect(find.text('الوقت ده مش محسوب على الصيانة.'), findsOneWidget);
    await tester.tap(find.byKey(const Key('pp_confirm_btn')));
    await tester.pumpAndSettle();
    expect(answer, (reason: 'making', note: 'بتتصنع في المخرطة'));
  });

  test('the order keeps its field facts from the server and in the phone', () {
    final order = WorkOrderRemoteMapper.fromSupabaseRow({
      'id': 'x', 'type': 'breakdown', 'status': 'pendingParts', 'priority': 'high', 'created_at': '2026-12-23T08:00:00Z',
      'work_kind': 'welding', 'hold_reason': 'purchase', 'running_percent': 75, 'down_since': '2026-12-23T09:00:00Z',
    });
    expect((order.workKind, order.holdReason, order.runningPercent), ('welding', 'purchase', 75));
    expect(order.downSince, DateTime.parse('2026-12-23T09:00:00Z'));
    expect(WorkOrderModel.fromJson(order.toJson()), order);
    expect(order.copyWith(backToOpen: true).runningPercent, isNull);
  });

  test('from one shift to the next and back, over midnight and the end of a month', () {
    expect(shiftStep('2026-12-01', 'shift1', forward: false), (day: '2026-11-30', shift: 'shift3'));
    expect(shiftStep('2026-11-30', 'shift3', forward: true), (day: '2026-12-01', shift: 'shift1'));
    expect(shiftStep('2026-12-10', 'shift1', forward: true), (day: '2026-12-10', shift: 'shift2'));
  });
}
