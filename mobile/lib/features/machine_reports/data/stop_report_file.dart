import 'dart:typed_data';

import '../../../core/chronology/shift_clock.dart';
import '../../../core/share/excel_book.dart';
import '../domain/models/machine_report.dart';
import '../domain/models/report_period.dart';
import '../domain/models/stop_event.dart';
import '../domain/models/stop_sections.dart';

/// What the engineer sees on the report page, ready to be written to a file.
class StopReportData {
  final List<StopEvent> events;
  final MachineReport machines;
  final ReportPeriod period;

  /// Department and type the report was limited to, in words.
  final String scope;
  final bool isArabic;
  final String Function(String code) departmentName;
  final String Function(StopEvent event) statusName;

  /// The one type that was chosen, or null for all of them.
  final StopKind? kind;

  /// What this person is not shown of the internal stops, and the same in words.
  final InternalView internal;
  final String note;

  /// Whether they are shown the internal stops of a department.
  final bool Function(String department) seesInternal;

  /// In words, when older stops were left out; otherwise empty.
  final String limit;

  const StopReportData({
    required this.events,
    required this.machines,
    required this.period,
    required this.scope,
    required this.isArabic,
    required this.departmentName,
    required this.statusName,
    this.kind,
    this.internal = InternalView.all,
    this.note = '',
    this.seesInternal = _everything,
    this.limit = '',
  });

  static bool _everything(String department) => true;

  String _day(DateTime d) =>
      '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

  String get fileName => 'cmms-report-${_day(period.from)}_${_day(period.lastDay)}.xlsx';
}

Future<void> shareStopReport(StopReportData data) =>
    shareExcel(buildStopReportFile(data), data.fileName);

/// The same sheets as the web: a summary, one for each type of stop, and one line per machine.
Uint8List buildStopReportFile(StopReportData d) {
  final from = d.period.from, to = d.period.to;
  String tx(String ar, String en) => d.isArabic ? ar : en;
  double round(double hours) => (hours * 100).round() / 100;
  double hoursOf(Iterable<StopEvent> events) => round(mergedStopHours(events, from, to));
  String when(DateTime? t) => t == null
      ? ''
      : '${d._day(t)} ${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';

  final sections = [
    for (final s in stopSections(d.events, from, to, d.internal))
      if (d.kind == null || s.kind == d.kind) s,
  ];
  final events = [for (final s in sections) ...s.events];
  final one = sections.length == 1;
  // A row without any cell is dropped by the package, so an empty line holds an empty text.
  const blank = [''];
  final limitRow = [if (d.limit.isNotEmpty) [tx('تنبيه', 'Note'), d.limit]];
  final noteRow = [if (d.note.isNotEmpty) [tx('التوقفات الداخلية', 'Internal stops'), d.note]];

  final internal = [for (final e in events) if (e.kind == StopKind.internal) e];
  List<List<Object?>> block(String title, List<StopGroup> groups) => [
        if (groups.isNotEmpty) ...[
          blank,
          [title, tx('العدد', 'Count'), tx('الساعات', 'Hours')],
          for (final g in groups) [g.label, g.count, round(g.hours)],
        ],
      ];
  final about = <List<Object?>>[
    [tx('الفترة', 'Period'), '${d._day(from)} → ${d._day(d.period.lastDay)}'],
    [tx('التقرير عن', 'Report for'), d.scope],
    [tx('عدد الماكينات', 'Machines'), d.machines.rows.length],
    [tx('نسبة التشغيل %', 'Running %'), d.machines.split.runningPercent],
    ...noteRow,
    ...limitRow,
    blank,
  ];
  final summary = (
    name: tx('الملخص', 'Summary'),
    widths: const <double>[34, 30, 12],
    headerRow: about.length,
    rows: <List<Object?>>[
      ...about,
      [tx('النوع', 'Type'), tx('العدد', 'Count'), tx('الساعات', 'Hours')],
      for (final s in sections) [s.kind.label(d.isArabic), s.events.length, round(s.hours)],
      if (!one) ...[
        [tx('الإجمالي', 'Total'), events.length, hoursOf(events)],
        [overlapNote(d.isArabic)],
      ],
      ...block(tx('التوقفات الداخلية حسب السبب', 'Internal stops by cause'),
          internalCauses(internal, from, to, isArabic: d.isArabic)),
      ...block(tx('التوقفات الداخلية حسب الوردية', 'Internal stops by shift'),
          internalShifts(internal, from, to, isArabic: d.isArabic)),
    ],
  );

  final placeHead = [tx('الماكينة', 'Machine'), tx('اسم الماكينة', 'Machine name'), tx('القسم', 'Department')];
  List<Object?> place(StopEvent e) => [e.code, e.name, d.departmentName(e.department)];
  final hoursHead = tx('الساعات في الفترة', 'Hours in period');
  final statusHead = tx('الحالة', 'Status');

  List<Object?> internalRow(StopEvent e) {
    final (shift, day) = shiftOf(e);
    // Older stops kept a type of their own.
    final old = StopKind.fromCode(e.cause);
    final hasOld = old != StopKind.internal && old != StopKind.unspecified;
    // Logged by shift and length: its clock times are not real, so they are left empty.
    final timed = e.byShift == null;
    return [
      ...place(e), [e.title.trim(), if (hasOld) '(${old.label(d.isArabic)})'].where((t) => t.isNotEmpty).join(' '),
      shift.plainName(d.isArabic), d._day(day), timed ? when(e.startedAt) : '', timed ? when(e.endedAt) : '',
      round(e.hours), d.statusName(e),
    ];
  }

  ExcelSheet typeSheet(StopSection s) {
    final isInternal = s.kind == StopKind.internal;
    final top = <List<Object?>>[
      [s.kind.label(d.isArabic)],
      [tx('العدد', 'Count'), s.events.length],
      [tx('الساعات', 'Hours'), round(s.hours)],
      ...limitRow,
      if (isInternal) ...noteRow,
      blank,
    ];
    return (
      name: s.kind.label(d.isArabic),
      widths: isInternal
          ? const [16, 26, 16, 34, 18, 13, 17, 17, 14, 14]
          : const [16, 17, 17, 11, 26, 16, 34, 24, 30, 22, 14, 16],
      headerRow: top.length,
      rows: [
        ...top,
        if (isInternal) ...[
          [
            ...placeHead, tx('السبب', 'Cause'), tx('الوردية', 'Shift'), tx('يوم الوردية', 'Shift day'),
            tx('البداية', 'Start'), tx('النهاية', 'End'), hoursHead, statusHead,
          ],
          for (final e in s.events) internalRow(e),
        ] else ...[
          [
            tx('كود الأمر', 'Order'), tx('البداية', 'Start'), tx('النهاية', 'End'), ...placeHead, tx('العطل', 'Problem'),
            tx('السبب', 'Cause'), tx('اللي اتعمل', 'Work done'), tx('الفني', 'Technician'), hoursHead, statusHead,
          ],
          for (final e in s.events)
            [
              e.workOrderCode ?? '', when(e.startedAt), when(e.endedAt), ...place(e), e.title, e.cause, e.actionTaken,
              e.technician, round(e.hours), d.statusName(e),
            ],
        ],
      ],
    );
  }

  final ofMachine = <(String, StopKind), List<StopEvent>>{};
  for (final e in events) {
    ofMachine.putIfAbsent((e.machineId, e.kind), () => []).add(e);
  }
  List<Object?> countAndHours(MachineReportRow r, StopKind kind) {
    final own = ofMachine[(r.machineId, kind)] ?? const <StopEvent>[];
    // Stops that are there but not shown to this person are left empty, not written as zero.
    if (own.isEmpty && kind == StopKind.internal && !d.seesInternal(r.department)) return ['', ''];
    return [own.length, hoursOf(own)];
  }

  final stopped = {for (final e in events) e.machineId};
  final machines = d.machines.rows.where((r) => stopped.contains(r.machineId) || (!one && r.split.hasStop)).toList()
    ..sort((a, b) => b.split.stopped.compareTo(a.split.stopped));
  final byMachine = (
    name: tx('حسب الماكينة', 'By machine'),
    widths: <double>[14, 26, 16, 11, for (final _ in sections) ...[18, 20], if (!one) 18],
    headerRow: 0,
    rows: <List<Object?>>[
      [
        ...placeHead, tx('تشغيل %', 'Running %'),
        for (final s in sections) ...[
          '${s.kind.label(d.isArabic)}: ${tx('العدد', 'count')}',
          '${s.kind.label(d.isArabic)}: ${tx('الساعات', 'hours')}',
        ],
        if (!one) tx('ساعات الوقوف كلها', 'All stopped hours'),
      ],
      for (final r in machines)
        [
          r.code, r.name, d.departmentName(r.department), r.split.runningPercent,
          for (final s in sections) ...countAndHours(r, s.kind),
          if (!one) round(r.split.stopped),
        ],
      if (limitRow.isNotEmpty || noteRow.isNotEmpty) ...[blank, ...limitRow, ...noteRow],
    ],
  );
  return buildExcel([summary, for (final s in sections) typeSheet(s), byMachine], isArabic: d.isArabic);
}

String overlapNote(bool isArabic) => isArabic
    ? 'لو الماكينة عليها توقفين في نفس الوقت، الإجمالي بيحسب الساعة مرة واحدة.'
    : 'When a machine had two stops at the same time, the total counts the hour once.';

/// For when the period has more stops than were asked for.
String limitNote(int count, bool isArabic) => isArabic
    ? 'التقرير فيه آخر $count توقف بس، فالأعداد والساعات ناقصة. اختار فترة أقصر عشان تشوف الكل.'
    : 'The report holds only the latest $count stops, so its counts and hours are short. Choose a shorter period to see all of them.';
