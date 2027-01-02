import 'package:flutter/foundation.dart';

import '../../../../core/chronology/plant_shift.dart';
import '../../../../core/chronology/shift_clock.dart';
import 'stop_event.dart';

/// How much of the internal stops the server shows this person: all of them,
/// their own departments', or none.
enum InternalView {
  all,
  some,
  none;

  static InternalView of(Iterable<String> departments, bool Function(String department) sees) {
    final seen = departments.where(sees).length;
    return seen == departments.length ? all : (seen == 0 ? none : some);
  }

  /// What they are not shown, in words; empty when they see everything.
  /// [present]: some internal stops are in the report all the same.
  String note({required bool present, required bool isArabic}) => switch (this) {
        all => '',
        some => isArabic
            ? 'التوقفات الداخلية ظاهرة لأقسامك بس، فنسبة التشغيل في باقي الأقسام محسوبة من غيرها.'
            : 'Internal stops are shown for your departments only, so the running share of the others leaves them out.',
        none => present
            ? (isArabic
                ? 'حسابك بيشوف جزء بس من التوقفات الداخلية، ونسبة التشغيل محسوبة من غير الباقي.'
                : 'Your account is shown only some of the internal stops; the running share leaves out the rest.')
            : (isArabic
                ? 'التوقفات الداخلية مش ظاهرة لحسابك، فنسبة التشغيل محسوبة من غيرها.'
                : 'Internal stops are not shown to your account, so the running share leaves them out.'),
      };
}

/// One type of stop with its own stops and the hours they took.
typedef StopSection = ({StopKind kind, List<StopEvent> events, double hours});

/// The report divided by type. Mechanical and electrical are always there, internal stops for
/// whoever is shown them, the other types only when there are some or they were [picked].
List<StopSection> stopSections(Iterable<StopEvent> events, DateTime from, DateTime to, InternalView internal,
    {Set<StopKind> picked = const {}}) {
  final byKind = {for (final kind in StopKind.values) kind: <StopEvent>[]};
  for (final e in events) {
    byKind[e.kind]!.add(e);
  }
  return [
    for (final MapEntry(key: kind, value: own) in byKind.entries)
      if (own.isNotEmpty ||
          picked.contains(kind) ||
          kind == StopKind.mechanical ||
          kind == StopKind.electrical ||
          kind == StopKind.internal && internal != InternalView.none)
        (kind: kind, events: own, hours: mergedStopHours(own, from, to)),
  ];
}

/// Sorted; what is equal stays in the order it came, as on the web.
List<T> ranked<T>(List<T> list, int Function(T a, T b) compare) {
  mergeSort(list, compare: compare);
  return list;
}

typedef StopGroup = ({String label, int count, double hours});

/// What the internal stops were for, the one that took longest first.
/// With [most], the rare ones after that many share the last line.
List<StopGroup> internalCauses(List<StopEvent> events, DateTime from, DateTime to,
    {required bool isArabic, int? most}) {
  final byCause = <String, List<StopEvent>>{};
  for (final e in events) {
    final cause = e.title.trim();
    byCause.putIfAbsent(cause.isEmpty ? (isArabic ? 'من غير سبب' : 'No cause given') : cause, () => []).add(e);
  }
  final groups = ranked([
    for (final MapEntry(key: label, value: own) in byCause.entries)
      (label: label, count: own.length, hours: mergedStopHours(own, from, to)),
  ], (a, b) => b.hours != a.hours ? b.hours.compareTo(a.hours) : b.count.compareTo(a.count));
  if (most == null || groups.length <= most + 1) return groups;
  final rest = [for (final g in groups.skip(most)) ...byCause[g.label]!];
  return [
    ...groups.take(most),
    (
      label: '${isArabic ? 'أسباب تانية' : 'Other causes'} (${groups.length - most})',
      count: rest.length,
      hours: mergedStopHours(rest, from, to),
    ),
  ];
}

/// The shift a stop was logged on, or the one its clock time falls in, and the day that shift began.
(PlantShift, DateTime) shiftOf(StopEvent e) {
  final known = e.byShift;
  if (known != null) return known;
  final shift = shiftAt(e.startedAt);
  return (shift, shift.lastDay(e.startedAt));
}

/// The internal stops of each shift, in the order of the day; shifts without any are left out.
List<StopGroup> internalShifts(List<StopEvent> events, DateTime from, DateTime to, {required bool isArabic}) {
  final byShift = {for (final shift in PlantShift.values) shift: <StopEvent>[]};
  for (final e in events) {
    byShift[shiftOf(e).$1]!.add(e);
  }
  return [
    for (final MapEntry(key: shift, value: own) in byShift.entries)
      if (own.isNotEmpty)
        (label: shift.plainName(isArabic), count: own.length, hours: mergedStopHours(own, from, to)),
  ];
}

/// "توقف واحد", "توقفين", "5 توقفات", "12 توقف".
String stopCount(int n, bool isArabic) {
  if (!isArabic) return '$n ${n == 1 ? 'stop' : 'stops'}';
  return switch (n) {
    1 => 'توقف واحد',
    2 => 'توقفين',
    >= 3 && <= 10 => '$n توقفات',
    _ => '$n توقف',
  };
}
