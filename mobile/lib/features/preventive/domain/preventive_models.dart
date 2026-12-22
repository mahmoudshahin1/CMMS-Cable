/// One preventive plan: what is checked and how often.
class PmPlan {
  final String id;
  final String nameAr;
  final String nameEn;
  final int? everyCount;
  final String everyUnit;
  final double? runHours;
  final bool fromCompletion;
  final int leadDays;
  final List<String> missingParts;

  const PmPlan({
    required this.id,
    required this.nameAr,
    required this.nameEn,
    required this.everyCount,
    required this.everyUnit,
    required this.runHours,
    required this.fromCompletion,
    required this.leadDays,
    this.missingParts = const [],
  });

  factory PmPlan.fromJson(Map<String, dynamic> j) => PmPlan(
        id: '${j['id']}',
        nameAr: '${j['name_ar'] ?? ''}',
        nameEn: '${j['name_en'] ?? j['name_ar'] ?? ''}',
        everyCount: (j['every_count'] as num?)?.toInt(),
        everyUnit: '${j['every_unit'] ?? 'day'}',
        runHours: (j['run_hours'] as num?)?.toDouble(),
        fromCompletion: j['from_completion'] == true,
        leadDays: (j['lead_days'] as num?)?.toInt() ?? 0,
        missingParts: [
          for (final p in (j['parts'] as List? ?? const []).cast<Map>())
            if ((p['on_hand'] as num? ?? 0) < (p['quantity'] as num? ?? 0)) '${p['code']}',
        ],
      );

  String name(bool isArabic) => isArabic || nameEn.isEmpty ? nameAr : nameEn;

  /// By running hours alone there is no date to draw.
  bool get hasDates => everyCount != null;
}

/// When one machine is due under one plan.
class PmLine {
  final String planId;
  final String machineId;
  final String code;
  final String department;
  final DateTime due;
  final DateTime? doneAt;
  final double? runHours;
  final String? orderId;
  final String? orderCode;
  final String? technician;

  const PmLine({
    required this.planId,
    required this.machineId,
    required this.code,
    required this.department,
    required this.due,
    this.doneAt,
    this.runHours,
    this.orderId,
    this.orderCode,
    this.technician,
  });

  factory PmLine.fromJson(Map<String, dynamic> j) => PmLine(
        planId: '${j['plan']}',
        machineId: '${j['machine']}',
        code: '${j['code']}',
        department: '${j['department'] ?? ''}',
        due: pmDay('${j['due']}'),
        doneAt: j['done_at'] == null ? null : pmDay('${j['done_at']}'.substring(0, 10)),
        runHours: (j['run_hours'] as num?)?.toDouble(),
        orderId: j['order'] as String?,
        orderCode: j['order_code'] as String?,
        technician: j['technician'] as String?,
      );
}

/// Days are kept in UTC so that adding one is always one day.
DateTime pmDay(String text) => DateTime.parse('${text.substring(0, 10)}T00:00:00Z');

/// The same step the server takes: 31 January and one month is the last day of February.
DateTime addEvery(DateTime day, int count, String unit) {
  if (unit != 'month') return day.add(Duration(days: count * (unit == 'week' ? 7 : 1)));
  final last = DateTime.utc(day.year, day.month + count + 1, 0).day;
  return DateTime.utc(day.year, day.month + count, day.day < last ? day.day : last);
}

enum PmMarkKind { late, order, due, expected, done }

typedef PmMark = ({DateTime day, PmMarkKind kind});

/// What to draw for one machine between two days: the last time it was done, the
/// date it is due, and the dates expected after that if nobody changes anything.
List<PmMark> pmMarks(PmLine line, PmPlan? plan, DateTime today, DateTime from, DateTime to) {
  if (plan == null) return const [];
  final marks = <PmMark>[if (line.doneAt != null) (day: line.doneAt!, kind: PmMarkKind.done)];
  if (plan.hasDates) {
    final late = line.due.isBefore(today);
    marks.add((day: line.due, kind: late ? PmMarkKind.late : line.orderId != null ? PmMarkKind.order : PmMarkKind.due));
    final base = late && plan.fromCompletion ? today : line.due;
    for (var k = 1; k <= 400; k++) {
      final day = addEvery(base, k * plan.everyCount!, plan.everyUnit);
      if (day.isAfter(to)) break;
      if (day.isAfter(today)) marks.add((day: day, kind: PmMarkKind.expected));
    }
  }
  return [for (final m in marks) if (!m.day.isBefore(from) && !m.day.isAfter(to)) m];
}

class PmBoard {
  final DateTime today;
  final Map<String, PmPlan> plans;
  final List<PmLine> lines;
  const PmBoard({required this.today, required this.plans, required this.lines});

  factory PmBoard.fromJson(Map<String, dynamic> j) {
    final plans = [for (final p in j['plans'] as List) PmPlan.fromJson(Map<String, dynamic>.from(p as Map))];
    return PmBoard(
      today: pmDay('${j['today']}'),
      plans: {for (final p in plans) p.id: p},
      lines: [for (final l in j['schedule'] as List) PmLine.fromJson(Map<String, dynamic>.from(l as Map))]
        ..sort((a, b) => a.due.compareTo(b.due)),
    );
  }

  int daysLeft(PmLine l) => l.due.difference(today).inDays;

  /// Due by its hours before its date comes.
  bool hoursNear(PmLine l) {
    final limit = plans[l.planId]?.runHours;
    return limit != null && l.runHours != null && l.runHours! >= limit * 0.9;
  }
}
