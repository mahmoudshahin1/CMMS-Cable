import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orning_and_evening_remembrances/core/theme/app_theme.dart';
import 'package:orning_and_evening_remembrances/features/preventive/data/preventive_repository.dart';
import 'package:orning_and_evening_remembrances/features/preventive/domain/preventive_models.dart';
import 'package:orning_and_evening_remembrances/features/preventive/presentation/screens/preventive_screen.dart';
import 'package:orning_and_evening_remembrances/features/stock/data/stock_repository.dart';
import 'package:orning_and_evening_remembrances/features/stock/presentation/screens/stock_screen.dart';
import 'package:orning_and_evening_remembrances/features/support/data/support_repository.dart';
import 'package:orning_and_evening_remembrances/features/support/presentation/widgets/contact_admin_sheet.dart';

final _json = {
  'today': '2026-12-23',
  'plans': [
    {'id': 'p1', 'name_ar': 'فحص أسبوعي', 'name_en': 'Weekly', 'every_count': 1, 'every_unit': 'week', 'from_completion': false, 'lead_days': 2, 'parts': []},
    {'id': 'p2', 'name_ar': 'تغيير زيت', 'name_en': 'Oil', 'every_count': null, 'every_unit': 'day', 'run_hours': 500, 'parts': [{'code': 'OIL', 'quantity': 2, 'on_hand': 1}]},
  ],
  'schedule': [
    {'plan': 'p1', 'machine': 'm1', 'code': 'DR01', 'department': 'drawing', 'due': '2026-12-28', 'done_at': '2026-12-21T08:00:00Z'},
    {'plan': 'p1', 'machine': 'm2', 'code': 'DR02', 'department': 'drawing', 'due': '2026-12-20'},
    {'plan': 'p2', 'machine': 'm1', 'code': 'DR01', 'department': 'drawing', 'due': '2036-01-01', 'run_hours': 470},
  ],
};

class _Board extends PreventiveRepository {
  const _Board();
  @override
  Future<PmBoard> board() async => PmBoard.fromJson(_json);
}

class _Store extends StockRepository {
  const _Store();
  @override
  Future<List<StockPart>> parts() async => const [
        StockPart(code: 'B1', name: 'Bearing', location: 'A-1', onHand: 12, low: false),
        StockPart(code: 'V1', name: 'Belt', location: '', onHand: 0, low: true),
      ];
}

class _Support extends SupportRepository {
  final sent = <String>[];
  @override
  Future<({String email, String whatsapp})> fetchContact() async => (email: 'a@b.c', whatsapp: '201000000000');
  @override
  Future<void> contactAdmin({required String id, required String name, required String login, required String message, required String phone, required String topic}) async =>
      sent.add('$topic|$name|$login|$message');
}

Widget _app(Widget child) => MaterialApp(
      theme: AppTheme.build(Brightness.light, const Locale('ar')),
      locale: const Locale('ar'),
      supportedLocales: const [Locale('ar'), Locale('en')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      home: child,
    );

void main() {
  test('dates step like the server, and a late one restarts from today', () {
    expect(addEvery(DateTime.utc(2027, 1, 31), 1, 'month'), DateTime.utc(2027, 2, 28));
    expect(addEvery(DateTime.utc(2027, 1, 31), 2, 'month'), DateTime.utc(2027, 3, 31));
    final board = PmBoard.fromJson(_json);
    final marks = pmMarks(board.lines.firstWhere((l) => l.code == 'DR01'), board.plans['p1'], board.today, DateTime.utc(2026, 12, 19), DateTime.utc(2027, 1, 8));
    expect([for (final m in marks) '${m.day.day}:${m.kind.name}'], ['21:done', '28:due', '4:expected']);
    expect(board.hoursNear(board.lines.last), isTrue);
    expect(board.plans['p2']!.missingParts, ['OIL']);
  });

  testWidgets('list, calendar and Gantt show the same machines', (tester) async {
    await tester.binding.setSurfaceSize(const Size(400, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(_app(const PreventiveScreen(repository: _Board())));
    await tester.pumpAndSettle();
    expect(find.text('متأخرة'), findsOneWidget);
    expect(find.text('DR02'), findsOneWidget);
    await tester.tap(find.byKey(const Key('pm_calendar')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('pm_day_2026-12-28')));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.text('DR01'), 200, scrollable: find.byType(Scrollable).last);
    expect(find.text('DR01'), findsWidgets);
    await tester.tap(find.byKey(const Key('pm_chart')));
    await tester.pumpAndSettle();
    expect(find.text('DR01'), findsOneWidget);
    expect(find.text('DR02'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('the store lists what runs out first', (tester) async {
    await tester.pumpWidget(_app(const StockScreen(repository: _Store())));
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(find.text('Belt')).dy, lessThan(tester.getTopLeft(find.text('Bearing')).dy));
    expect(find.text('خلصت'), findsOneWidget);
  });

  testWidgets('a locked person sends a message to the admin once', (tester) async {
    final support = _Support();
    await tester.pumpWidget(_app(Scaffold(body: SingleChildScrollView(child: ContactAdminForm(repository: support, topic: ContactTopic.locked, login: '830')))));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('contact_send')));
    await tester.pump();
    expect(support.sent, isEmpty);
    await tester.enterText(find.byKey(const Key('contact_name')), 'عامل');
    await tester.tap(find.byKey(const Key('contact_send')));
    await tester.pumpAndSettle();
    expect(support.sent.single, startsWith('locked|عامل|830|'));
    expect(find.text('رسالتك وصلت لمدير النظام'), findsOneWidget);
    expect(find.text('واتساب'), findsNothing);
  });
}
