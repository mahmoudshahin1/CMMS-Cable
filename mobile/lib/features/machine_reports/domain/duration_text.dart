import 'dart:math' as math;

import 'package:intl/intl.dart';

final _small = NumberFormat('#,##0.#', 'en'), _large = NumberFormat('#,##0', 'en');

/// 12.4 / 338 / 1,204 — one decimal only while it matters. Rounded here, as the formatter alone makes 2 of 2.05.
String reportNumberText(double value) => value < 100 ? _small.format((value * 10).round() / 10) : _large.format(value);

/// A length of time in the unit a person would use: minutes, hours or days.
String durationText(double hours, bool isArabic) {
  if (hours < 1) return '${math.max(1, (hours * 60).round())} ${isArabic ? 'دقيقة' : 'min'}';
  if (hours < 72) return '${reportNumberText(hours)} ${isArabic ? 'ساعة' : 'h'}';
  return '${reportNumberText(hours / 24)} ${isArabic ? 'يوم' : 'days'}';
}

/// The same, where there can be none at all.
String hoursText(double hours, bool isArabic) => hours > 0 ? durationText(hours, isArabic) : '0 ${isArabic ? 'ساعة' : 'h'}';
