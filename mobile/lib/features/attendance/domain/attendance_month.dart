/// The company month: from day 17 to day 16 unless the admin changed the day.
/// It carries the name of the month it ends in.
class AttendanceMonth {
  final DateTime start;
  const AttendanceMonth._(this.start);

  factory AttendanceMonth.of(DateTime day, int startDay) =>
      AttendanceMonth._(DateTime(day.year, day.day >= startDay ? day.month : day.month - 1, startDay));

  AttendanceMonth shift(int by) => AttendanceMonth._(DateTime(start.year, start.month + by, start.day));

  /// The last day, included.
  DateTime get end => DateTime(start.year, start.month + 1, start.day - 1);
  List<DateTime> get days =>
      [for (var d = start; !d.isAfter(end); d = DateTime(d.year, d.month, d.day + 1)) d];
}

String dayKey(DateTime d) =>
    '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

class Employee {
  final String id;
  final String code;
  final String name;
  final String department;
  const Employee({required this.id, required this.code, required this.name, required this.department});
}

class DayMark {
  final String kind;
  final double overtime;
  final String note;
  const DayMark({this.kind = '', this.overtime = 0, this.note = ''});

  bool get isEmpty => kind.isEmpty && overtime == 0 && note.isEmpty;
  DayMark copyWith({String? kind, double? overtime}) =>
      DayMark(kind: kind ?? this.kind, overtime: overtime ?? this.overtime, note: note);
}

/// What one worker's month adds up to, by kind of day.
({Map<String, int> kinds, double overtime}) monthTotals(Iterable<DayMark> marks) {
  final kinds = <String, int>{};
  var overtime = 0.0;
  for (final m in marks) {
    overtime += m.overtime;
    if (m.kind.isNotEmpty) kinds[m.kind] = (kinds[m.kind] ?? 0) + 1;
  }
  return (kinds: kinds, overtime: overtime);
}
