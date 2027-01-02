import 'package:flutter/widgets.dart';

import '../../../core/localization/app_strings.dart';
import '../domain/duration_text.dart';
import '../domain/models/machine_report.dart';

const _monthsAr = ['يناير', 'فبراير', 'مارس', 'أبريل', 'مايو', 'يونيو', 'يوليو', 'أغسطس', 'سبتمبر', 'أكتوبر', 'نوفمبر', 'ديسمبر'];
const _monthsEn = ['January', 'February', 'March', 'April', 'May', 'June', 'July', 'August', 'September', 'October', 'November', 'December'];

/// Words and numbers of the machine report pages, in the current language.
extension ReportFormat on BuildContext {
  String monthName(int month) => (isArabic ? _monthsAr : _monthsEn)[month - 1];
  String dayName(DateTime d) => '${d.day} ${monthName(d.month)}';

  /// 12.4 / 338 / 1,204 — one decimal only while it matters.
  String reportNumber(double value) => reportNumberText(value);

  /// A length of time in the unit a person would use: minutes, hours or days.
  String duration(double hours) => durationText(hours, isArabic);

  String _breakdownCount(int n) {
    if (!isArabic) return '$n ${n == 1 ? 'breakdown' : 'breakdowns'}';
    if (n == 1) return 'بلاغ عطل واحد';
    if (n == 2) return 'بلاغين أعطال';
    return n <= 10 ? '$n بلاغات أعطال' : '$n بلاغ عطل';
  }

  /// Why a machine stopped, in one line.
  String stopReasons(MachineReportRow row) {
    final types = [
      if (row.mechanicalCount > 0) isArabic ? 'ميكانيكا' : 'mechanical',
      if (row.electricalCount > 0) isArabic ? 'كهرباء' : 'electrical',
      if (row.bothCount > 0) isArabic ? 'ميكانيكا وكهرباء' : 'both',
    ].join(isArabic ? '، ' : ', ');
    return [
      if (row.breakdownCount > 0)
        '${_breakdownCount(row.breakdownCount)}${types.isEmpty ? '' : ' ($types)'}'
      else if (row.downtimeHours >= 0.1)
        isArabic ? 'عطل مستمر من قبل الفترة' : 'Breakdown carried over',
      if (row.internalStopCount > 0)
        '${row.internalStopCount} ${isArabic ? 'توقف داخلي' : 'internal stops'}',
    ].join(' · ');
  }
}
