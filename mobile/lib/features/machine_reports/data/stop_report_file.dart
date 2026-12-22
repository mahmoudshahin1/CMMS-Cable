import 'dart:typed_data';

import 'package:excel/excel.dart' as xl;

import '../../../core/share/file_share.dart';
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

const _xlsxType = 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet';

Future<void> shareStopReport(StopReportData data) =>
    FileShare.share(buildStopReportFile(data), name: data.fileName, type: _xlsxType);

/// The same three sheets as the web: a summary, every stop, one line per machine.
Uint8List buildStopReportFile(StopReportData d) {
  String tx(String ar, String en) => d.isArabic ? ar : en;
  double round(double hours) => (hours * 100).round() / 100;
  double hoursOf(Iterable<StopEvent> events) => round(mergedStopHours(events, d.period.from, d.period.to));
  String when(DateTime? t) => t == null
      ? ''
      : '${d._day(t)} ${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';
  String cause(StopEvent e) {
    if (e.kind != StopKind.internal) return e.cause;
    final kind = StopKind.fromCode(e.cause);
    return kind == StopKind.internal || kind == StopKind.unspecified ? '' : kind.label(d.isArabic);
  }

  final book = xl.Excel.createExcel();
  final firstSheet = book.getDefaultSheet()!;

  void write(String name, List<double> widths, List<List<Object?>> rows, {required int headerRow}) {
    final sheet = book[name];
    for (final row in rows) {
      sheet.appendRow([
        for (final value in row)
          switch (value) {
            null => null,
            int v => xl.IntCellValue(v),
            double v => xl.DoubleCellValue(v),
            _ => xl.TextCellValue(value.toString()),
          },
      ]);
    }
    for (var c = 0; c < rows[headerRow].length; c++) {
      sheet.cell(xl.CellIndex.indexByColumnRow(columnIndex: c, rowIndex: headerRow)).cellStyle =
          xl.CellStyle(bold: true);
    }
    for (var c = 0; c < widths.length; c++) {
      sheet.setColumnWidth(c, widths[c]);
    }
  }

  final summary = tx('الملخص', 'Summary');
  write(summary, const [26, 30, 12], [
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
  ], headerRow: 4);

  write(tx('التفاصيل', 'Details'), const [14, 17, 17, 11, 26, 16, 18, 34, 24, 30, 22, 12, 16], [
    [
      tx('كود الأمر', 'Order'), tx('البداية', 'Start'), tx('النهاية', 'End'), tx('الماكينة', 'Machine'), tx('اسم الماكينة', 'Machine name'),
      tx('القسم', 'Department'), tx('النوع', 'Type'), tx('العطل', 'Problem'), tx('السبب', 'Cause'),
      tx('اللي اتعمل', 'Work done'), tx('الفني', 'Technician'), tx('الساعات في الفترة', 'Hours in period'),
      tx('الحالة', 'Status'),
    ],
    for (final e in d.events)
      [
        e.workOrderCode ?? '', when(e.startedAt), when(e.endedAt), e.code, e.name, d.departmentName(e.department),
        e.kind.label(d.isArabic), e.title, cause(e), e.actionTaken, e.technician, round(e.hours), d.statusName(e),
      ],
  ], headerRow: 0);

  write(tx('حسب الماكينة', 'By machine'), const [11, 26, 16, 11, 14, 19, 13, 11, 11, 11], [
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
  ], headerRow: 0);

  book
    ..setDefaultSheet(summary)
    ..delete(firstSheet)
    // The package forgets the direction of a new sheet the first time it is
    // written, so it is set on sheets that were written once already.
    ..encode();
  for (final sheet in book.sheets.values) {
    sheet.isRTL = d.isArabic;
  }
  return Uint8List.fromList(book.encode()!);
}
