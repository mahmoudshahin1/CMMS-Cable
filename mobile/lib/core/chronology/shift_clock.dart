import '../auth/shift_session.dart';
import '../config/app_config.dart';
import 'plant_shift.dart';

/// The shifts as people name them when they log a stop, at the times the admin set.
extension ShiftClock on PlantShift {
  /// As the server knows it: shift1, shift2, shift3.
  String get key => 'shift${index + 1}';

  /// The same names as on the web.
  String plainName(bool isArabic) => switch (this) {
        PlantShift.shift1_Morning => isArabic ? 'وردية الصبح' : 'Morning shift',
        PlantShift.shift2_Evening => isArabic ? 'وردية بعد الضهر' : 'Afternoon shift',
        PlantShift.shift3_Night => isArabic ? 'وردية الليل' : 'Night shift',
      };

  /// Minutes after midnight.
  int get startMinute => AppConfig.instance.shiftStart(key, ShiftSession.defaultStarts[index]);

  PlantShift get _next => PlantShift.values[(index + 1) % PlantShift.values.length];

  int get lengthMinutes {
    final length = (_next.startMinute - startMinute) % 1440;
    return length == 0 ? 1440 : length;
  }

  /// "07:30 - 15:30"
  String get hours {
    String clock(int m) => '${(m ~/ 60).toString().padLeft(2, '0')}:${(m % 60).toString().padLeft(2, '0')}';
    return '${clock(startMinute)} - ${clock(_next.startMinute)}';
  }

  /// The day on which this shift last began.
  DateTime lastDay(DateTime now) =>
      DateTime(now.year, now.month, now.day - (now.hour * 60 + now.minute < startMinute ? 1 : 0));

  /// Two clock times (minutes after midnight) as moments; null unless both are inside
  /// the shift that began on [day], and in order.
  (DateTime, DateTime)? timesInside(DateTime day, int from, int to) {
    final into = (from - startMinute) % 1440;
    final lasts = (to - from) % 1440;
    if (lasts == 0 || into + lasts > lengthMinutes) return null;
    DateTime at(int minute) => DateTime(day.year, day.month, day.day, 0, startMinute + minute);
    return (at(into), at(into + lasts));
  }
}

PlantShift? shiftFromKey(String? key) {
  for (final s in PlantShift.values) {
    if (s.key == key) return s;
  }
  return null;
}

/// The shift that is running; before the first one starts it is still last night's.
PlantShift shiftAt(DateTime now) {
  final minute = now.hour * 60 + now.minute;
  final latestFirst = [...PlantShift.values]..sort((a, b) => b.startMinute - a.startMinute);
  return latestFirst.firstWhere((s) => s.startMinute <= minute, orElse: () => latestFirst.first);
}

/// 2027-01-02, as the server takes a day.
String dayKey(DateTime d) =>
    '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

/// 90 → "1 س 30 د".
String lengthText(int minutes, bool isArabic) {
  final h = minutes ~/ 60, m = minutes % 60;
  return [
    if (h > 0) '$h ${isArabic ? 'س' : 'h'}',
    if (m > 0 || h == 0) '$m ${isArabic ? 'د' : 'min'}',
  ].join(' ');
}
