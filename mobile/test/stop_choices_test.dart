import 'dart:convert';
import 'dart:io';

import 'package:excel/excel.dart' as xl;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orning_and_evening_remembrances/core/auth/people_names.dart';
import 'package:orning_and_evening_remembrances/core/chronology/plant_shift.dart';
import 'package:orning_and_evening_remembrances/core/localization/locale_cubit.dart';
import 'package:orning_and_evening_remembrances/core/share/pdf_writer.dart';
import 'package:orning_and_evening_remembrances/features/auth/data/mock_users.dart';
import 'package:orning_and_evening_remembrances/features/auth/presentation/cubit/auth_cubit.dart';
import 'package:orning_and_evening_remembrances/features/machine_reports/data/machine_report_repository.dart';
import 'package:orning_and_evening_remembrances/features/machine_reports/data/stop_report_file.dart';
import 'package:orning_and_evening_remembrances/features/machine_reports/domain/duration_text.dart';
import 'package:orning_and_evening_remembrances/features/machine_reports/domain/models/machine_report.dart';
import 'package:orning_and_evening_remembrances/features/machine_reports/domain/models/report_period.dart';
import 'package:orning_and_evening_remembrances/features/machine_reports/domain/models/stop_choices.dart';
import 'package:orning_and_evening_remembrances/features/machine_reports/domain/models/stop_event.dart';
import 'package:orning_and_evening_remembrances/features/machine_reports/presentation/screens/stop_report_screen.dart';
import 'package:orning_and_evening_remembrances/features/machine_reports/presentation/widgets/stop_event_widgets.dart';

import 'helpers/fake_auth_repository.dart';
import 'helpers/golden_fonts.dart';

// The same people, stops and answers as on the web (web/src/lib/__tests__/stopChoices.test.ts).
const _op1 = '00000000-0000-4000-8000-000000000001', _op2 = '00000000-0000-4000-8000-000000000002';
const _ahmed = '00000000-0000-4000-8000-000000000003', _sayed = '00000000-0000-4000-8000-000000000004';
const _ali = '00000000-0000-4000-8000-000000000005';
const _names = {_op1: 'محمد على', _op2: 'هدى', _ahmed: 'أحمد سمير', _sayed: 'سيد', _ali: 'علي'};
const _machineNames = {'DR01': 'DR01 · السحب 1', 'DR02': 'DR02', 'ST10': 'ST10', 'ST9': 'ST9'};

DateTime _at(int day, int hour) => DateTime(2027, 1, day, hour);

StopEvent _stop(
  String id, {
  String machine = 'DR01',
  StopKind kind = StopKind.mechanical,
  String title = 'كسر في السِّير',
  DateTime? start,
  DateTime? end,
  bool on = false,
  double hours = 2,
  String? reporter = _op1,
  List<String> people = const [_ahmed],
  List<double?> peopleHours = const [1.5],
  List<String> helpers = const [],
  double? repair = 1.5,
  DateTime? repaired,
  bool part = false,
  PlantShift? shift,
}) {
  final over = on ? null : end ?? _at(1, 10);
  final fault = kind != StopKind.internal;
  return StopEvent(
    id: id, workOrderId: fault ? 'w$id' : null, workOrderCode: fault ? 'DR01-$id' : null, machineId: machine, code: machine,
    name: machine == 'DR01' ? 'السحب 1' : machine, department: 'drawing', kind: kind, title: title, status: 'completed',
    startedAt: start ?? _at(1, 8), endedAt: over, hours: hours, reporter: reporter, people: people, peopleHours: peopleHours,
    helpers: helpers, repairHours: repair, repairedAt: fault && !part ? repaired ?? over : null, shift: shift,
    shiftDay: shift == null ? null : _at(1, 0),
  );
}

final _events = [
  _stop('1'),
  // Began in the morning, finished by the afternoon; two men and a helper.
  _stop('2', kind: StopKind.electrical, reporter: _op2, end: _at(1, 17), hours: 9, people: const [_ahmed, _sayed],
      peopleHours: const [1, 2.5], helpers: const [_ali], repair: 3.5),
  _stop('3', machine: 'DR02', start: _at(2, 1), on: true, hours: 5, people: const [], peopleHours: const [], repair: null,
      title: 'صوت عالى'),
  _stop('4', machine: 'DR02', peopleHours: const [null], repair: null),
  _stop('5', kind: StopKind.internal, title: 'تغيير مقاس', start: _at(2, 10), end: _at(2, 11), shift: PlantShift.shift3_Night,
      people: const [], peopleHours: const [], repair: null, reporter: null, hours: 1),
];
final _period = ReportPeriod.days(_at(1, 0), _at(2, 0));

ChoiceContext _context({bool isArabic = true, DateTime? until}) => ChoiceContext(
    isArabic: isArabic, departmentName: (c) => c, names: _names, machineNames: _machineNames, until: until);
final _ctx = _context();

Choices _choose(Map<ChoiceKey, Set<String>> picked, [String search = '']) => Choices(picked, search);
String _ids(Map<ChoiceKey, Set<String>> picked, [String search = '']) =>
    pickStops(_events, _choose(picked, search), _ctx).map((e) => e.id).join();

class _Plant extends MachineReportRepository {
  const _Plant();

  @override
  Future<MachineReport> report(DateTime from, DateTime to) async => const MachineReport([
        MachineReportRow(machineId: 'DR01', code: 'DR01', name: 'السحب 1', department: 'drawing', calendarHours: 48,
            runningHours: 38, downtimeHours: 9, internalStopCount: 1),
        MachineReportRow(machineId: 'DR02', code: 'DR02', department: 'drawing', calendarHours: 48, runningHours: 41,
            downtimeHours: 7),
        MachineReportRow(machineId: 'ST9', code: 'ST9', department: 'stranding', calendarHours: 48, runningHours: 48),
      ]);

  @override
  Future<List<StopEvent>> stopEvents(DateTime from, DateTime to,
          {String? machineId, DateTime? before, bool repairs = false}) async =>
      _events;
}

Finder _key(String key) => find.byKey(Key(key));

Future<void> _tap(WidgetTester t, String key) async {
  await t.ensureVisible(_key(key));
  await t.pumpAndSettle();
  await t.tap(_key(key));
  await t.pumpAndSettle();
}

Future<void> _pump(WidgetTester t, Widget screen, {Size size = const Size(390, 2600), String language = 'ar'}) async {
  t.view.physicalSize = size;
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  final auth = AuthCubit(FakeAuthRepository())..switchUser(MockUsers.maintenanceSupervisor);
  await t.pumpWidget(MultiBlocProvider(
    providers: [
      BlocProvider.value(value: auth),
      BlocProvider(create: (_) => LocaleCubit()..emit(Locale(language))),
    ],
    child: MaterialApp(
      locale: Locale(language),
      supportedLocales: const [Locale('ar'), Locale('en')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      theme: ThemeData(fontFamily: 'Cairo'),
      home: screen,
    ),
  ));
  await t.pumpAndSettle();
}

StopReportData _data(Map<ChoiceKey, Set<String>> picked, {String search = ''}) => StopReportData(
      events: _events, choices: _choose(picked, search), context: _context(until: _period.to), period: _period, scope: 'كل الأقسام',
      machines: const MachineReport([
        MachineReportRow(machineId: 'DR01', code: 'DR01', name: 'السحب 1', department: 'drawing', calendarHours: 48, runningHours: 38, downtimeHours: 9),
        MachineReportRow(machineId: 'DR02', code: 'DR02', department: 'drawing', calendarHours: 48, runningHours: 41, downtimeHours: 7),
      ]),
      statusName: (_) => 'اتقفل',
    );

void main() {
  setUpAll(loadGoldenFonts);

  group('the choices of the report', () {
    test('each narrows, and all hold together', () {
      expect(_ids({}), '12345');
      expect(_ids({ChoiceKey.machine: {'DR02'}}), '34');
      expect(_ids({ChoiceKey.machine: {'DR01', 'DR02'}, ChoiceKey.kind: {StopKind.electrical.code, 'internal'}}), '25');
      expect(_ids({ChoiceKey.reporter: {_op1}, ChoiceKey.shift: {'shift1'}}), '14');
      expect(_ids({ChoiceKey.shift: {'shift3'}}), '35'); // By the clock, and by the shift it was logged on.
      expect(_ids({ChoiceKey.fixed: {'shift2'}}), '2');
      expect(_ids({ChoiceKey.state: {'on'}}), '3');
      expect(_ids({ChoiceKey.cause: {'تغيير مقاس'}}), '5');
      expect(_ids({ChoiceKey.dept: {'stranding'}}), '');
    });

    test('a person is found by what he repaired and by what he helped with', () {
      expect(_ids({ChoiceKey.person: {_sayed}}), '2');
      expect(_ids({ChoiceKey.person: {_ali}}), '2');
      expect(_ids({ChoiceKey.person: {_ahmed}, ChoiceKey.kind: {'mechanical'}}), '14');
      expect(_ids({ChoiceKey.person: {nobody}}), '3'); // A fault nobody took; an internal stop is not one.
      expect(_ids({ChoiceKey.reporter: {nobody}}), '5');
    });

    test('searches every word, however it is spelled', () {
      expect(_ids({}, 'السير'), '124');
      expect(_ids({}, 'صوت عالي'), '3');
      expect(_ids({}, 'احمد dr02'), '4');
      expect(_ids({}, 'سمير غير موجود'), '');
      expect(searchable('أُولى ٣ خَزّان'), 'اولي 3 خزان');
    });

    test('counts what every list still holds next to the other choices, and keeps what is picked', () {
      List<String> list(ChoiceKey key, Map<ChoiceKey, Set<String>> picked, [List<String> always = const []]) =>
          [for (final o in optionsOf(_events, key, _choose(picked), _ctx, always: always)) '${o.label}=${o.count}'];
      expect(list(ChoiceKey.kind, {ChoiceKey.kind: {'mechanical'}}), ['ميكانيكا=3', 'كهرباء=1', 'توقفات داخلية=1']);
      expect(list(ChoiceKey.person, {}), ['أحمد سمير=3', 'سيد=1', 'علي=1', 'من غير اسم من الصيانة=1']);
      expect(list(ChoiceKey.person, {ChoiceKey.machine: {'DR02'}, ChoiceKey.person: {_sayed}}),
          ['أحمد سمير=1', 'سيد=0', 'من غير اسم من الصيانة=1']);
      expect(list(ChoiceKey.machine, {ChoiceKey.kind: {'internal'}}, ['ST10', 'ST9', 'DR01']),
          ['DR01 · السحب 1=1', 'ST9=0', 'ST10=0']);
      expect(list(ChoiceKey.shift, {}), ['وردية الصبح=3', 'وردية الليل=2']);
    });

    test('says in words what was picked', () {
      final words = choicesInWords(_choose({ChoiceKey.machine: {'DR01'}, ChoiceKey.person: {_ahmed, _sayed}}, ' سير '), _ctx);
      expect([for (final (_, title, text) in words) '$title: $text'],
          ['الماكينة: DR01 · السحب 1', 'شخص الصيانة: أحمد سمير، سيد', 'كلمة البحث: سير']);
      expect(_choose({ChoiceKey.machine: {'x'}, ChoiceKey.dept: {'d'}, ChoiceKey.kind: {'internal'}}).narrows, isFalse);
      expect(_choose({ChoiceKey.person: {'x'}}).narrows, isTrue);
      expect(_choose({}, ' ').isEmpty, isTrue);
    });

    test('names the crew', () {
      expect(_ctx.crewText(_events[1]), 'أحمد سمير، سيد (مساعد: علي)');
      expect(_ctx.crewText(_stop('x', people: const [], helpers: const [_ali])), 'مساعد: علي');
      expect(_ctx.crewText(_events[4]), '');
    });
  });

  group('how much each of them did', () {
    List<StopTotals> rows(TotalsBy by, [Map<ChoiceKey, Set<String>> picked = const {}, DateTime? until]) =>
        stopTotals(_events, _choose(picked), by, _period, _context(until: until));
    (int, int, double?, int, int) of(List<StopTotals> list, String value) {
      final r = list.firstWhere((r) => r.value == value);
      return (r.count, r.finished, r.repair, r.unknown, r.helped);
    }

    test('of a person: his faults, those that are over, his own hours, and those he only helped with', () {
      final t = rows(TotalsBy.person);
      expect(of(t, _ahmed), (3, 3, 2.5, 1, 0));
      expect(t.firstWhere((r) => r.value == _ahmed).kinds, {StopKind.mechanical: 2, StopKind.electrical: 1});
      expect(of(t, _sayed), (1, 1, 2.5, 0, 0));
      expect(of(t, _ali), (1, 1, null, 0, 1)); // Over, and his hours are not recorded.
      expect(of(t, nobody), (1, 0, null, 0, 0));
      expect(t.last.value, nobody);
    });

    test('of a shift: what began on it, and apart from that what it finished', () {
      final t = rows(TotalsBy.shift);
      expect(t.map((r) => r.value), ['shift1', 'shift2', 'shift3']);
      expect(of(t, 'shift1'), (3, 2, 1.5, 1, 0));
      expect(of(t, 'shift2'), (0, 1, 3.5, 0, 0));
      expect((t.last.count, t.last.finished), (2, 0));
    });

    test('of one that was picked: that one alone, with all it did', () {
      // The afternoon began nothing, and finished what began in the morning.
      final second = rows(TotalsBy.shift, {ChoiceKey.shift: {'shift2'}});
      expect((second.length, second.single.count, second.single.finished, second.single.repair), (1, 0, 1, 3.5));
      final first = rows(TotalsBy.shift, {ChoiceKey.fixed: {'shift1'}});
      expect((first.single.value, first.single.count, first.single.finished), ('shift1', 3, 2));
      expect(rows(TotalsBy.person, {ChoiceKey.person: {_ahmed}}).map((r) => r.value), [_ahmed]);
      // Only the hours of the person that was picked.
      expect(of(rows(TotalsBy.shift, {ChoiceKey.person: {_sayed}}), 'shift2'), (0, 1, 2.5, 0, 0));
      expect(of(rows(TotalsBy.shift, {ChoiceKey.person: {_ali}}), 'shift2'), (0, 1, null, 1, 0));
    });

    test('a fault counts once, when it was repaired for good, and not after the period', () {
      final part = [_stop('p', repaired: _at(1, 18)), _stop('q', part: true)];
      final t = stopTotals(part, const Choices(), TotalsBy.shift, _period, _ctx);
      expect([for (final r in t) (r.value, r.count, r.finished)], [('shift1', 2, 0), ('shift2', 0, 1)]);
      expect(rows(TotalsBy.shift, {}, _at(1, 12)).map((r) => r.value), isNot(contains('shift2')));
      expect(of(rows(TotalsBy.person, {}, _at(1, 12)), _sayed), (1, 0, 2.5, 0, 0));
    });

    test('of a machine and an operator: an hour with two stops is counted once', () {
      final m = rows(TotalsBy.machine).firstWhere((r) => r.value == 'DR01');
      expect((m.count, m.hours), (3, 10.0));
      expect(rows(TotalsBy.reporter).last.label, 'مش متسجّل');
    });

    test('a period with five thousand stops is quick', () {
      final many = [for (var i = 0; i < 1000; i++) for (final n in [0, 1, 2, 3, 4]) _stop('$i-$n', machine: 'DR0${n % 2 + 1}')];
      final clock = Stopwatch()..start();
      final c = _choose({ChoiceKey.shift: {'shift1'}}, 'dr0');
      for (final key in ChoiceKey.values) {
        optionsOf(many, key, c, _ctx);
      }
      stopTotals(many, c, TotalsBy.person, _period, _ctx);
      expect(clock.elapsedMilliseconds, lessThan(3000));
    });
  });

  test('a length of time is rounded as on the web, also none at all', () {
    expect([for (final h in [0.0, 0.5, 1.15, 2.05, 2.55, 71.95, 100.0]) hoursText(h, true)],
        ['0 ساعة', '30 دقيقة', '1.2 ساعة', '2.1 ساعة', '2.6 ساعة', '72 ساعة', '4.2 يوم']);
  });

  testWidgets('a fault that is here for its repair only says so, and stood no time', (t) async {
    await _pump(t, Scaffold(body: StopEventRow(event: _stop('9', hours: 0), from: _at(2, 0), people: 'الصيانة: سيد')), size: const Size(320, 640));
    expect(find.text('0 ساعة'), findsOneWidget);
    expect(find.text('وقفت قبل الفترة، وإصلاحها خلص فيها · الصيانة: سيد'), findsOneWidget);
  });

  test('reads who was on a stop as the server sends it', () {
    final e = StopEvent.fromJson(const {
      'event_id': 'x', 'kind': 'mechanical', 'started_at': '2027-01-02T08:00:00Z', 'ended_at': null, 'hours': 1, 'reporter': 'a',
      'people': ['b', 'c'], 'people_hours': [1.5, null], 'helpers': ['d'], 'repair_hours': 1.5, 'repaired_at': '2027-01-02T10:00:00Z',
    });
    expect((e.reporter, e.hoursOf('b'), e.hoursOf('c'), e.hoursOf('d')), ('a', 1.5, null, null));
    expect(e.crew, ['b', 'c', 'd']);
    expect(e.repairedAt!.toUtc(), DateTime.utc(2027, 1, 2, 10));
    // None of it has to be there.
    final old = StopEvent.fromJson(const {'event_id': 'x', 'kind': 'internal', 'started_at': '2027-01-02T08:00:00Z', 'hours': 1});
    expect((old.reporter, old.repairHours), (null, null));
    expect(old.crew, isEmpty);
  });

  group('the files', () {
    Map<String, String> sheets(StopReportData data) => {
          for (final MapEntry(key: name, value: sheet) in xl.Excel.decodeBytes(buildStopReportFile(data)).tables.entries)
            name: [for (final row in sheet.rows) row.map((c) => '${c?.value ?? ''}').join('|')].join('\n'),
        };

    test('Excel holds what was picked and says so', () {
      final all = sheets(_data({}));
      expect(all.keys, containsAll(['الملخص', 'ميكانيكا', 'كهرباء', 'حسب الوردية', 'حسب المشغّل', 'حسب شخص الصيانة']));
      expect(all['الملخص'], contains('نسبة التشغيل %'));
      expect(all['كهرباء'], contains('أحمد سمير، سيد|علي|'));

      final some = sheets(_data({ChoiceKey.person: {_sayed}, ChoiceKey.fixed: {'shift2'}}));
      expect(some['الملخص'], contains('شخص الصيانة|سيد'));
      expect(some['الملخص'], contains('الوردية اللي خلّصت الإصلاح|وردية بعد الضهر'));
      expect(some['الملخص'], isNot(contains('نسبة التشغيل %')));
      expect(some['حسب شخص الصيانة'], contains('سيد|1|1|2.5'));
      expect(some['حسب شخص الصيانة'], isNot(contains('أحمد')));
      // The other types are there with a true zero; only the picked ones when types were picked.
      expect(sheets(_data({ChoiceKey.kind: {StopKind.electrical.code}})).keys, isNot(contains('ميكانيكا')));
    });

    test('PDF holds the same, and is a PDF', () {
      final input = stopReportPdf(_data({ChoiceKey.person: {_sayed}}), _at(3, 9));
      expect(input.blocks.whereType<PdfFacts>().single.rows, contains(('شخص الصيانة', 'سيد')));
      final person = input.blocks.whereType<PdfTable>().firstWhere((t) => t.columns.first.title == 'شخص الصيانة');
      expect(person.rows.single.take(4), ['سيد', '1', '1', '2.5 ساعة']);
      expect(input.blocks.whereType<PdfTable>().last.rows.single, contains('أحمد سمير، سيد (مساعد: علي)'));
      Uint8List font(String name) => File('assets/fonts/Cairo-$name.ttf').readAsBytesSync();
      final bytes = makePdf(input, (regular: PdfFont(font('Regular')), bold: PdfFont(font('Bold'))));
      expect(latin1.decode(bytes.take(5).toList()), '%PDF-');
      expect(latin1.decode(bytes.skip(bytes.length - 6).toList()), '%%EOF\n');
    });
  });

  test('both files are written aside and handed to the phone', () async {
    final folder = Directory.systemTemp.createTempSync();
    addTearDown(() => folder.deleteSync(recursive: true));
    final messenger = TestWidgetsFlutterBinding.ensureInitialized().defaultBinaryMessenger;
    final shared = <(String, String, int)>[];
    const paths = MethodChannel('plugins.flutter.io/path_provider'), share = MethodChannel('cmms/share');
    messenger
      ..setMockMethodCallHandler(paths, (_) async => folder.path)
      ..setMockMethodCallHandler(share, (call) async {
        final file = File('${(call.arguments as Map)['path']}');
        shared.add((file.uri.pathSegments.last, '${(call.arguments as Map)['type']}', file.lengthSync()));
        return null;
      });
    addTearDown(() => messenger
      ..setMockMethodCallHandler(paths, null)
      ..setMockMethodCallHandler(share, null));
    await shareStopReport(_data({}), ReportFormatKind.pdf);
    await shareStopReport(_data({}), ReportFormatKind.excel);
    expect([for (final (name, _, _) in shared) name],
        ['cmms-report-2027-01-01_2027-01-02.pdf', 'cmms-report-2027-01-01_2027-01-02.xlsx']);
    expect(shared.first.$2, 'application/pdf');
    expect([for (final (_, _, size) in shared) size > 5000], [true, true]);
  });

  group('the page', () {
    setUp(() {
      PeopleNames.instance.clear();
      PeopleNames.instance.fetchForTest =
          (ids) async => [for (final id in ids) {'id': id, 'full_name': _names[id], 'role': 'MAINTENANCE_TECH'}];
    });
    tearDown(() {
      PeopleNames.instance.fetchForTest = null;
      PeopleNames.instance.clear();
    });

    testWidgets('a person and a shift are picked from their lists, and that is what is sent', (t) async {
      StopReportData? sent;
      await _pump(t, StopReportScreen(
        repository: const _Plant(), initialPeriod: _period, share: (data, _) async => sent = data,
      ));
      expect(find.byType(StopEventRow), findsNWidgets(5));
      expect(find.textContaining('أحمد سمير، سيد (مساعد: علي)'), findsOneWidget);
      expect(_key('report_narrowed'), findsNothing);

      await _tap(t, 'choice_person');
      expect(find.text('أحمد سمير'), findsOneWidget);
      await _tap(t, 'pick_$_ahmed');
      await _tap(t, 'choice_done');
      expect(find.text('شخص الصيانة: أحمد سمير'), findsOneWidget);
      expect(find.byType(StopEventRow), findsNWidgets(3));
      expect(_key('report_narrowed'), findsOneWidget);

      await _tap(t, 'choice_fixed');
      await _tap(t, 'pick_shift2');
      await _tap(t, 'choice_done');
      expect(_key('stop_event_2'), findsOneWidget);
      expect(find.byType(StopEventRow), findsOneWidget);

      await _tap(t, 'report_pdf_btn');
      expect(pickStops(sent!.events, sent!.choices, sent!.context).map((e) => e.id), ['2']);

      await _tap(t, 'choice_fixed_end');
      expect(find.byType(StopEventRow), findsNWidgets(3));
      await _tap(t, 'choices_clear');
      expect(find.byType(StopEventRow), findsNWidgets(5));
    });

    testWidgets('the totals say how much each did, and open the stops behind them', (t) async {
      await _pump(t, StopReportScreen(repository: const _Plant(), initialPeriod: _period));
      await _tap(t, 'report_view_person');
      expect(find.descendant(of: _key('total_$_sayed'), matching: find.text('2.5 ساعة')), findsOneWidget);
      await _tap(t, 'total_$_sayed');
      expect(_key('stop_event_2'), findsOneWidget);
      expect(find.byType(StopEventRow), findsOneWidget);
      await _tap(t, 'choices_clear');

      await _tap(t, 'report_view_shift');
      await _tap(t, 'finished_shift2');
      expect(_key('stop_event_2'), findsOneWidget);
      expect(find.byType(StopEventRow), findsOneWidget);
      await _tap(t, 'choices_clear');
      await _tap(t, 'report_view_reporter');
      await _tap(t, 'total_$_op2');
      expect(find.byType(StopEventRow), findsOneWidget);
    });

    testWidgets('the search waits for a pause, and the button does not', (t) async {
      StopReportData? sent;
      await _pump(t, StopReportScreen(
        repository: const _Plant(), initialPeriod: _period, share: (data, _) async => sent = data,
      ));
      await t.enterText(find.descendant(of: _key('report_search'), matching: find.byType(TextField)), 'صوت');
      await t.pump();
      expect(find.byType(StopEventRow), findsNWidgets(5));
      await t.pump(const Duration(milliseconds: 300));
      expect(_key('stop_event_3'), findsOneWidget);
      expect(find.byType(StopEventRow), findsOneWidget);
      await t.enterText(find.descendant(of: _key('report_search'), matching: find.byType(TextField)), 'هدى');
      await t.tap(_key('report_share_btn'));
      await t.pumpAndSettle();
      expect(sent!.choices.search, 'هدى');
    });

    for (final (language, width) in [('ar', 320.0), ('en', 320.0), ('en', 390.0)]) {
      testWidgets('everything fits a phone $width wide in $language', (t) async {
        await _pump(t, StopReportScreen(repository: const _Plant(), initialPeriod: _period), size: Size(width, 2600), language: language);
        for (final v in ['machine', 'shift', 'reporter', 'person']) {
          await _tap(t, 'report_view_$v');
        }
        await _tap(t, 'choice_machine');
        await _tap(t, 'pick_DR01');
        await _tap(t, 'choice_done');
        expect(t.takeException(), isNull);
      });
    }
  });
}
