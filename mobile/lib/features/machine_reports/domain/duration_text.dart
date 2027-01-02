import 'dart:math' as math;

import 'package:intl/intl.dart';

/// 12.4 / 338 / 1,204 — one decimal only while it matters.
String reportNumberText(double value) => NumberFormat(value < 100 ? '#,##0.#' : '#,##0', 'en').format(value);

/// A length of time in the unit a person would use: minutes, hours or days.
String durationText(double hours, bool isArabic) {
  if (hours < 1) return '${math.max(1, (hours * 60).round())} ${isArabic ? 'دقيقة' : 'min'}';
  if (hours < 72) return '${reportNumberText(hours)} ${isArabic ? 'ساعة' : 'h'}';
  return '${reportNumberText(hours / 24)} ${isArabic ? 'يوم' : 'days'}';
}

/// The same, where there can be none at all.
String hoursText(double hours, bool isArabic) => hours > 0 ? durationText(hours, isArabic) : '0 ${isArabic ? 'ساعة' : 'h'}';
