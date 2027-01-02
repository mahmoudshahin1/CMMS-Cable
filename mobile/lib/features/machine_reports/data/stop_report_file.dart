import 'dart:isolate';
import 'dart:typed_data';

import 'package:flutter/services.dart';

import '../../../core/chronology/shift_clock.dart';
import '../../../core/share/excel_book.dart';
import '../../../core/share/file_share.dart';
import '../../../core/share/pdf_writer.dart';
import '../domain/duration_text.dart';
import '../domain/models/machine_report.dart';
import '../domain/models/report_period.dart';
import '../domain/models/stop_choices.dart';
import '../domain/models/stop_event.dart';
import '../domain/models/stop_sections.dart';

enum ReportFormatKind {
  excel('xlsx'),
  pdf('pdf');

  final String extension;
  const ReportFormatKind(this.extension);
}

/// What the engineer sees on the report page, ready to be written to a file.
class StopReportData {
  /// Every stop that could be picked from; [choices] say which of them are in the report.
  final List<StopEvent> events;
  final Choices choices;
  final ChoiceContext context;

  /// The machines of the chosen departments and machines.
  final MachineReport machines;
  final ReportPeriod period;

  /// Department or machine, in words.
  final String scope;
  final String Function(StopEvent event) statusName;

  /// What this person is not shown of the internal stops, and the same in words.
  final InternalView internal;
  final String note;

  /// Whether they are shown the internal stops of a department.
  final bool Function(String department) seesInternal;

  /// In words, when older stops were left out; otherwise empty.
  final String limit;

  const StopReportData({
    required this.events,
    this.choices = const Choices(),
    required this.context,
    required this.machines,
    required this.period,
    required this.scope,
    required this.statusName,
    this.internal = InternalView.all,
    this.note = '',
    this.seesInternal = _everything,
    this.limit = '',
  });

  static bool _everything(String department) => true;

  bool get isArabic => context.isArabic;
  String fileName(ReportFormatKind kind) => 'cmms-report-${dayKey(period.from)}_${dayKey(period.lastDay)}.${kind.extension}';
}

/// [paper]: how wide it is in the PDF; 0 leaves the column to Excel. [hours]: written as a duration on paper.
/// [paperOnly]: not in Excel, where its parts have columns of their own.
typedef _Column = ({String title, double paper, bool hours, bool figure, bool paperOnly});

/// [about]: the note is about the internal stops this person is not shown.
typedef _Table = ({String name, List<_Column> columns, List<List<Object?>> rows, bool total, String note, String about});

/// What the files hold, the same as the web's: the choices and the totals, one table for each type of stop,
/// then by machine, shift, operator and maintenance person. Excel and PDF are both written from this.
typedef _Content = ({
  String title,
  List<(String, Object)> facts,
  List<(String, String)> notes,
  String limitTitle,
  List<_Table> summary,
  List<(StopSection, _Table)> kinds,
  List<_Table> groups,
});

_Column _text(String title, [double paper = 0]) => (title: title, paper: paper, hours: false, figure: false, paperOnly: false);
_Column _figure(String title, double paper) => (title: title, paper: paper, hours: false, figure: true, paperOnly: false);
_Column _hours(String title, double paper) => (title: title, paper: paper, hours: true, figure: true, paperOnly: false);

/// 2027-01-02 07:30
String _moment(DateTime? t) => t == null
    ? ''
    : '${dayKey(t)} ${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';

_Content _content(StopReportData d) {
  final from = d.period.from, to = d.period.to;
  final ctx = d.context, choices = d.choices, isArabic = d.isArabic;
  final tx = ctx.tx;
  double hoursOf(Iterable<StopEvent> events) => mergedStopHours(events, from, to);

  final types = {for (final code in choices[ChoiceKey.kind]) StopKind.fromCode(code)};
  final sections = [
    for (final s in stopSections(pickStops(d.events, choices, ctx), from, to, d.internal, picked: types))
      if (types.isEmpty || types.contains(s.kind)) s,
  ];
  final events = [for (final s in sections) ...s.events];
  final many = sections.length > 1;
  final narrowed = choices.narrows;
  // With types picked, only their stops; without, every machine that lost time and its running share.
  final whole = !narrowed && types.isEmpty;

  final count = _figure(tx('العدد', 'Count'), 1), hours = _hours(tx('الساعات', 'Hours'), 1.4);
  List<_Table> block(String name, String first, List<StopGroup> groups) => [
        if (groups.isNotEmpty)
          (
            name: name, columns: [_text(first, 5), count, hours], total: false, note: '', about: '',
            rows: [for (final g in groups) [g.label, g.count, g.hours]],
          ),
      ];
  final internal = [for (final e in events) if (e.kind == StopKind.internal) e];
  final summary = <_Table>[
    (
      name: tx('نوع التوقف', 'Type of stop'),
      columns: [_text(tx('النوع', 'Type'), 5), count, hours],
      total: many,
      note: many ? overlapNote(isArabic) : '',
      about: '',
      rows: [
        for (final s in sections) [s.kind.label(isArabic), s.events.length, s.hours],
        if (many) [tx('الإجمالي', 'Total'), events.length, hoursOf(events)],
      ],
    ),
    ...block(tx('التوقفات الداخلية حسب السبب', 'Internal stops by cause'), tx('السبب', 'Cause'),
        internalCauses(internal, from, to, isArabic: isArabic)),
    ...block(tx('التوقفات الداخلية حسب الوردية', 'Internal stops by shift'), tx('الوردية', 'Shift'),
        internalShifts(internal, from, to, isArabic: isArabic)),
  ];

  final hidden = tx('التوقفات الداخلية', 'Internal stops');
  List<Object?> place(StopEvent e) => [e.code, e.name, ctx.departmentName(e.department)];
  List<_Column> placeHead([double name = 0]) =>
      [_text(tx('الماكينة', 'Machine'), 6.2), _text(tx('اسم الماكينة', 'Machine name'), name), _text(tx('القسم', 'Department'), 8)];
  final start = _text(tx('البداية', 'Start'), 7.6), end = _text(tx('النهاية', 'End'), 7.6);
  final inPeriod = _hours(tx('الساعات في الفترة', 'Hours in period'), 6), status = _text(tx('الحالة', 'Status'), 6.5);
  // A fault that is here for its repair only: the machine stood before the period and ran in part since.
  String state(StopEvent e) => [
        d.statusName(e),
        if (e.endedAt?.isBefore(from) ?? false) tx('وقفت قبل الفترة', 'stood before the period'),
      ].join(' · ');

  List<Object?> internalRow(StopEvent e) {
    final (shift, day) = shiftOf(e);
    // Older stops kept a type of their own.
    final old = StopKind.fromCode(e.cause);
    final hasOld = old != StopKind.internal && old != StopKind.unspecified;
    // Logged by shift and length: its clock times are not real, so they are left empty.
    final timed = e.byShift == null;
    return [
      ...place(e), [e.title.trim(), if (hasOld) '(${old.label(isArabic)})'].where((t) => t.isNotEmpty).join(' '),
      shift.plainName(isArabic), dayKey(day), timed ? _moment(e.startedAt) : '', timed ? _moment(e.endedAt) : '',
      if (e.reporter case final id?) ctx.personName(id) else '', e.hours, state(e),
    ];
  }

  List<Object?> faultRow(StopEvent e) => [
        e.workOrderCode ?? '', _moment(e.startedAt), _moment(e.endedAt), ...place(e), e.title, e.cause, e.actionTaken,
        if (e.reporter case final id?) ctx.personName(id) else '',
        e.people.isEmpty ? e.technician : ctx.people(e.people), ctx.people(e.helpers),
        e.crew.isEmpty ? e.technician : ctx.crewText(e),
        _moment(e.repairStartedAt), e.people.isEmpty ? '' : _moment(e.repairedAt), e.repairHours,
        shiftOf(e).$1.plainName(isArabic), ctx.fixedOn(e)?.plainName(isArabic) ?? '', e.hours, state(e),
      ];

  final List<(StopSection, _Table)> kinds = [
    for (final s in sections)
      if (s.kind == StopKind.internal)
        (
          s,
          (
            name: s.kind.label(isArabic), total: false, note: d.note, about: hidden,
            columns: [
              ...placeHead(), _text(tx('السبب', 'Cause'), 18), _text(tx('الوردية', 'Shift'), 8),
              _text(tx('يوم الوردية', 'Shift day'), 7.6), start, end, _text(tx('سجّله', 'Logged by'), 10), inPeriod, status,
            ],
            rows: [for (final e in s.events) internalRow(e)],
          ),
        )
      else
        (
          s,
          (
            name: s.kind.label(isArabic), total: false, note: '', about: '',
            columns: [
              _text(tx('كود الأمر', 'Order'), 7.4), start, end, ...placeHead(), _text(tx('العطل', 'Problem'), 13),
              _text(tx('السبب', 'Cause'), 11), _text(tx('اللي اتعمل', 'Work done'), 12),
              _text(tx('المشغّل (اللي بلّغ)', 'Operator (reported by)'), 8), _text(tx('الصيانة', 'Maintenance')),
              _text(tx('المساعدين', 'Helpers')),
              (title: tx('الصيانة', 'Maintenance'), paper: 11.0, hours: false, figure: false, paperOnly: true),
              _text(tx('بداية الإصلاح', 'Repair start')), _text(tx('نهاية الإصلاح', 'Repair end')),
              _hours(tx('ساعات الإصلاح', 'Repair hours'), 6), _text(tx('وردية البداية', 'Shift it began on'), 7),
              _text(tx('وردية نهاية الإصلاح', 'Shift that finished it')), inPeriod, status,
            ],
            rows: [for (final e in s.events) faultRow(e)],
          ),
        ),
  ];

  final ofMachine = <String, List<StopEvent>>{};
  for (final e in events) {
    ofMachine.putIfAbsent(e.machineId, () => []).add(e);
  }
  List<StopEvent> own(MachineReportRow r) => ofMachine[r.machineId] ?? const [];
  final lost = {for (final r in d.machines.rows) r.machineId: whole && many ? r.split.stopped : hoursOf(own(r))};
  List<Object?> countAndHours(MachineReportRow r, StopKind kind) {
    final some = [for (final e in own(r)) if (e.kind == kind) e];
    // Stops that are there but not shown to this person are left empty, not written as zero.
    if (some.isEmpty && kind == StopKind.internal && !d.seesInternal(r.department)) return [null, null];
    return [some.length, hoursOf(some)];
  }

  final machines = ranked(
    d.machines.rows.where((r) => own(r).isNotEmpty || (whole && many && r.split.hasStop)).toList(),
    (a, b) => lost[b.machineId]!.compareTo(lost[a.machineId]!),
  );
  final _Table byMachine = (
    name: tx('حسب الماكينة', 'By machine'), total: false, note: d.note, about: hidden,
    columns: [
      ...placeHead(12),
      if (whole) _figure(tx('تشغيل %', 'Running %'), 5),
      for (final s in sections) ...[
        _figure('${s.kind.label(isArabic)}: ${tx('العدد', 'count')}', 5),
        _hours('${s.kind.label(isArabic)}: ${tx('الساعات', 'hours')}', 6),
      ],
      if (many)
        _hours(whole ? tx('ساعات الوقوف كلها', 'All stopped hours') : tx('ساعات اللي في التقرير', 'Hours of those in the report'), 6),
    ],
    rows: [
      for (final r in machines)
        [
          r.code, r.name, ctx.departmentName(r.department), if (whole) r.split.runningPercent,
          for (final s in sections) ...countAndHours(r, s.kind),
          if (many) lost[r.machineId],
        ],
    ],
  );

  _Table totals(TotalsBy by, String name) {
    final rows = stopTotals(d.events, choices, by, d.period, ctx);
    final columns = totalsColumns(
      by,
      [for (final k in StopKind.values) if (sections.any((s) => s.kind == k) || rows.any((r) => r.kinds.containsKey(k))) k],
      isArabic,
      unknown: rows.any((r) => r.unknown > 0),
    );
    return (
      name: name, total: false, note: totalsNote(by, isArabic), about: '',
      columns: [
        _text(by == TotalsBy.shift ? tx('الوردية', 'Shift') : by.key.title(isArabic), 14),
        for (final c in columns) c.hours ? _hours(c.title, 6) : _figure(c.title, 6),
      ],
      rows: [for (final r in rows) [r.label, for (final c in columns) c.value(r) ?? '—']],
    );
  }

  final limitTitle = tx('تنبيه', 'Note');
  return (
    title: tx('تقرير التوقفات', 'Stop report'),
    facts: [
      (tx('الفترة', 'Period'), tx('من ${dayKey(from)} لحد ${dayKey(d.period.lastDay)}', '${dayKey(from)} to ${dayKey(d.period.lastDay)}')),
      (tx('التقرير عن', 'Report for'), d.scope),
      for (final (key, title, words) in choicesInWords(choices, ctx))
        if (key != ChoiceKey.dept && key != ChoiceKey.machine) (title, words),
      if (!narrowed) ...[
        (tx('عدد الماكينات', 'Machines'), d.machines.rows.length),
        (tx('نسبة التشغيل %', 'Running %'), d.machines.split.runningPercent),
      ],
    ],
    notes: [if (d.note.isNotEmpty) (hidden, d.note), if (d.limit.isNotEmpty) (limitTitle, d.limit)],
    limitTitle: limitTitle,
    summary: summary,
    kinds: kinds,
    groups: [
      byMachine,
      for (final t in [
        totals(TotalsBy.shift, tx('حسب الوردية', 'By shift')),
        totals(TotalsBy.reporter, tx('حسب المشغّل', 'By operator')),
        totals(TotalsBy.person, tx('حسب شخص الصيانة', 'By maintenance person')),
      ])
        if (t.rows.isNotEmpty) t,
    ],
  );
}

/// The same sheets as the web: a summary, one for each type of stop, one for each way of adding up.
Uint8List buildStopReportFile(StopReportData d) => buildExcel(_sheets(d), isArabic: d.isArabic);

List<ExcelSheet> _sheets(StopReportData d) {
  final c = _content(d);
  final tx = d.context.tx;
  // A row without any cell is dropped by the package, so an empty line holds an empty text.
  const blank = [''];
  Object? cell(Object? v) => v is double ? (v * 100).round() / 100 : v ?? '';
  List<Object?> heads(_Table t) => [for (final col in t.columns) if (!col.paperOnly) col.title];
  List<List<Object?>> cells(_Table t) => [
        for (final row in t.rows) [for (final (i, v) in row.indexed) if (!t.columns[i].paperOnly) cell(v)],
      ];
  List<List<Object?>> noteRow(_Table t) => [if (t.note.isNotEmpty) [if (t.about.isNotEmpty) t.about, t.note]];
  final limit = [for (final (title, text) in c.notes) if (title == c.limitTitle) [title, text]];
  List<double> widths(_Table t) => [
        for (final (i, col) in t.columns.indexed)
          if (!col.paperOnly)
            [
              col.title.length + 2, for (final row in t.rows.take(200)) '${cell(row[i])}'.length + 2,
            ].fold(10, (a, b) => b > a ? b : a).clamp(10, 40).toDouble(),
      ];

  final about = [for (final (title, value) in c.facts) [title, value], for (final (title, text) in c.notes) [title, text]];
  return [
    (
      name: tx('الملخص', 'Summary'),
      widths: const [34, 30, 12],
      headerRow: about.length + 1,
      rows: [...about, for (final t in c.summary) ...[blank, heads(t), ...cells(t), ...noteRow(t)]],
    ),
    for (final (s, t) in c.kinds)
      (
        name: t.name,
        widths: widths(t),
        headerRow: 4 + limit.length + noteRow(t).length,
        rows: [
          [t.name],
          [tx('العدد', 'Count'), s.events.length],
          [tx('الساعات', 'Hours'), cell(s.hours)],
          ...limit,
          ...noteRow(t),
          blank,
          heads(t),
          ...cells(t),
        ],
      ),
    for (final t in c.groups)
      (
        name: t.name,
        widths: widths(t),
        headerRow: 0,
        rows: [heads(t), ...cells(t), if (limit.isNotEmpty || t.note.isNotEmpty) ...[blank, ...limit, ...noteRow(t)]],
      ),
  ];
}

const _kindColor = {
  StopKind.mechanical: '1D63C4', StopKind.electrical: 'F59E0B', StopKind.both: '7c3aed', StopKind.internal: '0f9b8e',
  StopKind.unspecified: '94a3b8',
};

/// The same on paper: the choices and the totals first, then every stop.
PdfInput stopReportPdf(StopReportData d, DateTime made) {
  final c = _content(d);
  final tx = d.context.tx;
  PdfTable table(_Table t, [double share = 1]) {
    final shown = [for (final (i, col) in t.columns.indexed) if (col.paper > 0) (i, col)];
    return PdfTable(
      columns: [for (final (_, col) in shown) (title: col.title, width: col.paper, figure: col.figure)],
      rows: [
        for (final row in t.rows)
          [for (final (i, col) in shown) switch (row[i]) { null => '—', num v when col.hours => hoursText(v.toDouble(), d.isArabic), final v => '$v' }],
      ],
      total: t.total,
      share: share,
    );
  }

  List<PdfBlock> note(String text) => [if (text.isNotEmpty) PdfNote(text)];
  return (
    blocks: [
      PdfTitle(c.title, '${c.facts.first.$2}'),
      PdfFacts([for (final (title, value) in c.facts.skip(1)) (title, '$value'), ...c.notes]),
      for (final t in c.summary) ...[PdfHeading(t.name), table(t, 0.6), ...note(t.note)],
      for (final t in c.groups)
        if (t.rows.isNotEmpty) ...[PdfHeading(t.name), ...note(t.note), table(t)],
      for (final (s, t) in c.kinds) ...[
        PdfHeading(t.name,
            aside: '${stopCount(s.events.length, d.isArabic)} · ${hoursText(s.hours, d.isArabic)}', color: _kindColor[s.kind]!),
        ...note(t.note),
        if (t.rows.isNotEmpty) table(t) else PdfNote(tx('مفيش توقفات بالاختيارات دي.', 'No stops with these choices.')),
      ],
    ],
    rtl: d.isArabic,
    title: '${c.title} ${dayKey(d.period.from)} - ${dayKey(d.period.lastDay)}',
    foot: '${c.title} · ${tx('اتعمل', 'Made')} ${_moment(made)}',
    page: tx('صفحة {n} من {of}', 'Page {n} of {of}'),
  );
}

/// A long report takes seconds to write, so the page is left free meanwhile.
Future<Uint8List> _writeExcel(List<ExcelSheet> sheets, bool isArabic) =>
    Isolate.run(() => buildExcel(sheets, isArabic: isArabic));
Future<Uint8List> _writePdf(PdfInput input, Uint8List regular, Uint8List bold) =>
    Isolate.run(() => makePdf(input, (regular: PdfFont(regular), bold: PdfFont(bold))));

Future<void> shareStopReport(StopReportData data, ReportFormatKind kind) async {
  if (kind == ReportFormatKind.excel) {
    return shareExcel(await _writeExcel(_sheets(data), data.isArabic), data.fileName(kind));
  }
  Future<Uint8List> font(String name) async => Uint8List.sublistView(await rootBundle.load('assets/fonts/Cairo-$name.ttf'));
  final regular = await font('Regular'), bold = await font('Bold');
  final input = stopReportPdf(data, DateTime.now());
  final bytes = await _writePdf(input, regular, bold);
  await FileShare.share(bytes, name: data.fileName(kind), type: 'application/pdf');
}

String overlapNote(bool isArabic) => isArabic
    ? 'لو الماكينة عليها توقفين في نفس الوقت، الإجمالي بيحسب الساعة مرة واحدة.'
    : 'When a machine had two stops at the same time, the total counts the hour once.';

/// For when the period has more stops than were asked for.
String limitNote(int count, bool isArabic) => isArabic
    ? 'التقرير فيه آخر $count توقف بس، فالأعداد والساعات ناقصة. اختار فترة أقصر عشان تشوف الكل.'
    : 'The report holds only the latest $count stops, so its counts and hours are short. Choose a shorter period to see all of them.';
