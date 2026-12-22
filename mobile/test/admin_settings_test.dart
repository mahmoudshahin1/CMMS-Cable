import 'package:excel/excel.dart' as xl;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orning_and_evening_remembrances/core/config/app_config.dart';
import 'package:orning_and_evening_remembrances/core/errors/friendly_error.dart';
import 'package:orning_and_evening_remembrances/core/navigation/role_nav_config.dart';
import 'package:orning_and_evening_remembrances/core/theme/app_theme.dart';
import 'package:orning_and_evening_remembrances/features/attendance/data/attendance_file.dart';
import 'package:orning_and_evening_remembrances/features/attendance/data/attendance_repository.dart';
import 'package:orning_and_evening_remembrances/features/attendance/domain/attendance_month.dart';
import 'package:orning_and_evening_remembrances/features/attendance/presentation/screens/attendance_screen.dart';
import 'package:orning_and_evening_remembrances/features/auth/domain/enums/user_role.dart';
import 'package:orning_and_evening_remembrances/features/requests/data/request_repository.dart';
import 'package:orning_and_evening_remembrances/features/requests/domain/models/request_models.dart';
import 'package:orning_and_evening_remembrances/features/requests/presentation/screens/request_detail_screen.dart';
import 'package:orning_and_evening_remembrances/features/requests/presentation/screens/requests_screen.dart';

final _flow = RequestFlow.fromJson({
  'id': 'f', 'code': 'WR', 'name_ar': 'طلب إصلاح', 'name_en': 'Workshop request', 'icon': 'hammer',
  'status': 'trial', 'target': 'machine',
  'fields': [
    {'key': 'qty', 'ar': 'العدد', 'en': 'Quantity', 'type': 'number', 'required': true, 'step': ''},
    {'key': 'po', 'ar': 'رقم الطلب', 'en': 'Order number', 'type': 'text', 'required': true, 'step': 'order'},
  ],
  'steps': [
    {'id': 's3', 'code': 'order', 'position': 3, 'name_ar': 'طلب من بره', 'name_en': 'Order outside', 'actor': 'making_workshop', 'route': 'outside'},
    {'id': 's1', 'code': 'approve', 'position': 1, 'name_ar': 'موافقة المهندس', 'name_en': 'Engineer approval', 'actor': 'department_engineer'},
    {'id': 's2', 'code': 'where', 'position': 2, 'name_ar': 'جوه ولا بره', 'name_en': 'Inside or outside', 'actor': 'making_workshop', 'asks_route': true},
    {'id': 's4', 'code': 'make', 'position': 4, 'name_ar': 'التصنيع', 'name_en': 'Make it', 'actor': 'making_workshop', 'route': 'inside'},
  ],
  'units': const [],
});

RequestItem _item(String step) => RequestItem.fromJson({
      'id': 'r', 'code': 'WR-001', 'flow_id': 'f', 'department': 'DRAWING', 'title': 'Capstan', 'data': {'qty': 2},
      'urgent': true, 'status': 'open', 'step_id': step,
      'step_since': '2026-12-20T08:00:00Z', 'created_at': '2026-12-20T08:00:00Z',
    });

class _FakeRequests extends RequestRepository {
  final String step;
  final List<(String, String?)> acts = [];
  _FakeRequests(this.step);

  @override
  Future<List<RequestFlow>> flows() async => [_flow];
  @override
  Future<RequestOverview> overview() async =>
      RequestOverview(flows: [_flow], items: [_item(step)], waitingForMe: {'r'}, sendable: {'f'});
  @override
  Future<({RequestItem item, List<RequestEvent> events, List<String> files, bool mine})?> detail(String id) async =>
      (item: _item(step), events: <RequestEvent>[], files: <String>[], mine: true);
  @override
  Future<void> act(RequestItem item, String action,
          {String note = '', String? route, Map<String, String> data = const {}}) async =>
      acts.add((action, route));
}

class _FakeAttendance extends AttendanceRepository {
  final List<Map<String, DayMark>> saved = [];
  @override
  Future<List<Employee>> employees() async => const [
        Employee(id: 'a', code: 'S-001', name: 'Sample one', department: 'DRAWING'),
        Employee(id: 'b', code: 'S-002', name: 'Sample two', department: 'DRAWING'),
      ];
  @override
  Future<Map<String, Map<String, DayMark>>> marks(List<String> ids, DateTime from, DateTime to) async => {
        'a': {dayKey(DateTime.now()): const DayMark(kind: 'present', overtime: 2)},
      };
  @override
  Future<void> save(DateTime day, Map<String, DayMark> byEmployee) async => saved.add(byEmployee);
}

Widget _app(Widget home) => MaterialApp(theme: AppTheme.getLightTheme(), home: home);

void main() {
  tearDown(() => AppConfig.instance.setForTest(null));

  test('the company month runs from day 17 to day 16', () {
    final m = AttendanceMonth.of(DateTime(2026, 12, 22), 17);
    expect((m.start, m.end), (DateTime(2026, 12, 17), DateTime(2027, 1, 16)));
    expect(AttendanceMonth.of(DateTime(2027, 1, 16), 17).start, m.start);
    expect(AttendanceMonth.of(DateTime(2027, 1, 17), 17).start, DateTime(2027, 1, 17));
    expect(m.shift(-1).start, DateTime(2026, 11, 17));
    expect(m.days.length, 31);
    final t = monthTotals(const [DayMark(kind: 'present', overtime: 1.5), DayMark(kind: 'present'), DayMark(kind: 'absent')]);
    expect(t.kinds, {'present': 2, 'absent': 1});
    expect(t.overtime, 1.5);
  });

  test('the department file has a line for each worker and a column for each day', () {
    final month = AttendanceMonth.of(DateTime(2026, 12, 22), 17);
    final book = xl.Excel.decodeBytes(buildAttendanceFile(
      team: const [Employee(id: 'a', code: 'S-001', name: 'One', department: 'DRAWING')],
      marks: {'a': {'2026-12-18': const DayMark(kind: 'present', overtime: 2)}},
      month: month,
      kinds: const [DayKind(code: 'present', ar: 'حضور', en: 'Present', group: 'present')],
      department: 'Drawing',
      isArabic: false,
    ));
    expect([for (final c in book['Month'].rows[2]) '${c?.value}'], ['S-001', 'One', '1', '2']);
    final days = book['Day by day'].rows;
    expect(days[0].length, 2 + 31);
    expect('${days[1][3]?.value}', 'Present +2.0');
  });

  test('a request shows only the steps of the answer it got', () {
    expect([for (final s in _flow.stepsFor(null)) s.code], ['approve', 'where']);
    expect([for (final s in _flow.stepsFor('inside')) s.code], ['approve', 'where', 'make']);
    expect([for (final s in _flow.stepsFor('outside')) s.code], ['approve', 'where', 'order']);
  });

  test('a rule of the path is explained in plain words', () {
    expect(friendlyRule('PostgrestException(message: FLOW_APPROVAL_REQUIRED: موافقة المدير, code: P0001)', true),
        'لازم الأول: موافقة المدير');
    expect(friendlyRule('FLOW: photo_required, code: P0001', false), contains('photo'));
    expect(friendlyRule('failure_code_required', true), isNull);
  });

  testWidgets('pages the admin hides leave the bar, and the others keep their place', (tester) async {
    late BuildContext ctx;
    await tester.pumpWidget(_app(Builder(builder: (c) {
      ctx = c;
      return const SizedBox();
    })));
    expect(RoleNavConfig.build(ctx, UserRole.plantManager, 0).tabs.length, 4);
    AppConfig.instance.setForTest({'permissions': ['page_analytics']});
    final nav = RoleNavConfig.build(ctx, UserRole.plantManager, 0);
    expect(nav.slots, [0, 2, 3]);
    expect(nav.screens.length, 3);
  });

  testWidgets('the list opens on what waits for this person', (tester) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(_app(RequestsScreen(repository: _FakeRequests('s1'))));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('request_WR-001')), findsOneWidget);
    expect(find.byKey(const Key('flow_WR')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('the inside or outside step cannot be passed without an answer', (tester) async {
    final repo = _FakeRequests('s2');
    await tester.pumpWidget(_app(RequestDetailScreen(requestId: 'r', repository: repo)));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('request_next')));
    await tester.pumpAndSettle();
    expect(repo.acts, isEmpty);
    await tester.tap(find.byKey(const Key('route_outside')));
    await tester.pump();
    await tester.tap(find.byKey(const Key('request_next')));
    await tester.pumpAndSettle();
    expect(repo.acts, [('next', 'outside')]);
  });

  testWidgets('anyone who sees a request can answer, and only its sender can cancel it', (tester) async {
    final repo = _FakeRequests('s1');
    await tester.pumpWidget(_app(RequestDetailScreen(requestId: 'r', repository: repo)));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.byKey(const Key('request_comment_send')), 200, scrollable: find.byType(Scrollable).first);
    expect(find.byKey(const Key('request_cancel')), findsNothing);
    await tester.enterText(find.byKey(const Key('request_comment')), 'when will it be ready?');
    await tester.tap(find.byKey(const Key('request_comment_send')));
    await tester.pumpAndSettle();
    expect(repo.acts, [('comment', null)]);

    AppConfig.instance.setForTest({'is_admin': true, 'permissions': <String>[]});
    await tester.pumpWidget(_app(RequestDetailScreen(key: UniqueKey(), requestId: 'r', repository: repo)));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.byKey(const Key('request_cancel')), 200, scrollable: find.byType(Scrollable).first);
    await tester.tap(find.byKey(const Key('request_cancel')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('request_cancel_yes')));
    await tester.pumpAndSettle();
    expect(repo.acts.last, ('cancel', null));
  });

  testWidgets('one tap records the rest of the team, without touching who is already recorded', (tester) async {
    AppConfig.instance.setForTest({
      'attendance': true,
      'settings': {
        'attendance':
            '{"status":"trial","month_start_day":17,"rest_days":[],"kinds":[{"code":"present","ar":"حضور","en":"Present","group":"present"}]}',
      },
    });
    final repo = _FakeAttendance();
    await tester.pumpWidget(_app(AttendanceScreen(repository: repo)));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('attendance_fill')));
    await tester.pumpAndSettle();
    expect(repo.saved.single.keys, ['b']);
    expect(repo.saved.single['b']!.kind, 'present');
    expect(find.byKey(const Key('attendance_fill')), findsNothing);
  });
}
