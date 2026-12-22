import 'dart:typed_data';

import '../../../core/config/app_config.dart';
import '../../../core/share/excel_book.dart';
import '../domain/attendance_month.dart';

/// The month of one department, as on the web: a line for each worker, then day by day.
Uint8List buildAttendanceFile({
  required List<Employee> team,
  required Map<String, Map<String, DayMark>> marks,
  required AttendanceMonth month,
  required List<DayKind> kinds,
  required String department,
  required bool isArabic,
}) {
  String tx(String ar, String en) => isArabic ? ar : en;
  final label = {for (final k in kinds) k.code: k.label(isArabic)};
  final days = month.days;
  String cell(DayMark? m) => m == null
      ? ''
      : [label[m.kind] ?? m.kind, if (m.overtime > 0) '+${m.overtime}'].where((x) => x.isNotEmpty).join(' ');
  return buildExcel([
    (
      name: tx('ملخص الشهر', 'Month'),
      widths: [12, 28, for (final _ in kinds) 14, 14],
      headerRow: 1,
      rows: [
        [tx('القسم', 'Department'), department, dayKey(month.start), dayKey(month.end)],
        [tx('الكود', 'Code'), tx('الاسم', 'Name'), for (final k in kinds) k.label(isArabic), tx('إضافي (ساعات)', 'Overtime (hours)')],
        for (final e in team)
          () {
            final t = monthTotals((marks[e.id] ?? const {}).values);
            return <Object?>[e.code, e.name, for (final k in kinds) t.kinds[k.code] ?? 0, t.overtime];
          }(),
      ],
    ),
    (
      name: tx('يوم بيوم', 'Day by day'),
      widths: [12, 28, for (final _ in days) 12],
      headerRow: 0,
      rows: [
        [tx('الكود', 'Code'), tx('الاسم', 'Name'), for (final d in days) '${d.day}/${d.month}'],
        for (final e in team) [e.code, e.name, for (final d in days) cell(marks[e.id]?[dayKey(d)])],
      ],
    ),
  ], isArabic: isArabic);
}
