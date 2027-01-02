import 'dart:typed_data';

import '../../../core/chronology/shift_clock.dart';
import '../../../core/share/excel_book.dart';
import '../domain/models/machine_report.dart';
import '../domain/models/report_period.dart';
import '../domain/models/stop_event.dart';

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

  const StopReportData({
    required this.events,
    required this.machines,
    required this.period,
    required this.scope,
    required this.isArabic,
    required this.departmentName,
    required this.statusName,
  });

  String _day(DateTime d) =>
      '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

  String get fileName => 'cmms-report-${_day(period.from)}_${_day(period.lastDay)}.xlsx';
}

Future<void> shareStopReport(StopReportData data) =>
    shareExcel(buildStopReportFile(data), data.fileName);

/// The same three sheets as the web: a summary, every stop, one line per machine.
Uint8List buildStopReportFile(StopReportData d) {
  String tx(String ar, String en) => d.isArabic ? ar : en;
  double round(double hours) => (hours * 100).round() / 100;
  double hoursOf(Iterable<StopEvent> events) => round(mergedStopHours(events, d.period.from, d.period.to));
  String when(DateTime? t) => t == null
      ? ''
      : '${d._day(t)} ${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';
  // A stop logged by shift has no clock times to show.
  String start(StopEvent e) => switch (e.byShift) {
        (final shift, final day) => '${d._day(day)} · ${shift.plainName(d.isArabic)}',
        null => when(e.startedAt),
      };
  String cause(StopEvent e) {
    if (e.kind != StopKind.internal) return e.cause;
    final kind = StopKind.fromCode(e.cause);
    return kind == StopKind.internal || kind == StopKind.unspecified ? '' : kind.label(d.isArabic);
  }

  return buildExcel([
    (name: tx('الملخص', 'Summary'), widths: const [26, 30, 12], headerRow: 4, rows: [
    [tx('الفترة', 'Period'), '${d._day(d.period.from)} → ${d._day(d.period.lastDay)}'],
    [tx('التقرير عن', 'Report for'), d.scope],
    [tx('عدد الماكينات', 'Machines'), d.machines.rows.length],
    [tx('نسبة التشغيل %', 'Running %'), d.machines.split.runningPercent],
    [tx('النوع', 'Type'), tx('العدد', 'Count'), tx('الساعات', 'Hours')],
    for (final kind in StopKind.values)
      [
        kind.label(d.isArabic),
        d.events.where((e) => e.kind == kind).length,
        hoursOf(d.events.where((e) => e.kind == kind)),
      ],
    [tx('الإجمالي', 'Total'), d.events.length, hoursOf(d.events)],
    ]),
    (name: tx('التفاصيل', 'Details'), widths: const [14, 26, 17, 11, 26, 16, 18, 34, 24, 30, 22, 12, 16], headerRow: 0, rows: [
    [
      tx('كود الأمر', 'Order'), tx('البداية', 'Start'), tx('النهاية', 'End'), tx('الماكينة', 'Machine'), tx('اسم الماكينة', 'Machine name'),
      tx('القسم', 'Department'), tx('النوع', 'Type'), tx('العطل', 'Problem'), tx('السبب', 'Cause'),
      tx('اللي اتعمل', 'Work done'), tx('الفني', 'Technician'), tx('الساعات في الفترة', 'Hours in period'),
      tx('الحالة', 'Status'),
    ],
    for (final e in d.events)
      [
        e.workOrderCode ?? '', start(e), e.byShift == null ? when(e.endedAt) : '', e.code, e.name, d.departmentName(e.department),
        e.kind.label(d.isArabic), e.title, cause(e), e.actionTaken, e.technician, round(e.hours), d.statusName(e),
      ],
    ]),
    (name: tx('حسب الماكينة', 'By machine'), widths: const [11, 26, 16, 11, 14, 19, 13, 11, 11, 11], headerRow: 0, rows: [
    [
      tx('الماكينة', 'Machine'), tx('اسم الماكينة', 'Machine name'), tx('القسم', 'Department'),
      tx('تشغيل %', 'Running %'), tx('ساعات الأعطال', 'Breakdown hours'),
      tx('ساعات التوقف الداخلي', 'Internal stop hours'), tx('عدد البلاغات', 'Breakdowns'),
      tx('ميكانيكا', 'Mechanical'), tx('كهرباء', 'Electrical'), tx('الاتنين', 'Both'),
    ],
    for (final r in d.machines.stopped)
      [
        r.code, r.name, d.departmentName(r.department), r.split.runningPercent, round(r.split.breakdown),
        round(r.split.other), r.breakdownCount, r.mechanicalCount, r.electricalCount, r.bothCount,
      ],
    ]),
  ], isArabic: d.isArabic);
}
