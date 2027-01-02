import '../../../../core/chronology/plant_shift.dart';
import '../../../../core/chronology/shift_clock.dart';
import 'report_period.dart';
import 'stop_event.dart';
import 'stop_sections.dart';

/// What the reader of the report picks: every choice narrows the stops, and all of them hold together.
/// Inside one choice any of the picked values will do (this machine or that one). As on the web (`stopChoices.ts`).
enum ChoiceKey {
  dept('القسم', 'Department', 'القسم', 'Department'),
  machine('الماكينة', 'Machine', 'الماكينة', 'Machine'),
  kind('نوع التوقف', 'Type of stop', 'النوع', 'Type'),
  shift('الوردية اللي بدأ فيها', 'Shift it began on', 'وردية البداية', 'Starting shift'),
  reporter('المشغّل (اللي سجّل البلاغ)', 'Operator (who reported it)', 'المشغّل', 'Operator'),
  person('شخص الصيانة', 'Maintenance person', 'شخص الصيانة', 'Maintenance person'),
  fixed('الوردية اللي خلّصت الإصلاح', 'Shift that finished the repair', 'وردية الإصلاح', 'Repair shift'),
  cause('سبب التوقف الداخلي', 'Cause of an internal stop', 'السبب الداخلي', 'Internal cause'),
  state('الحالة', 'State', 'الحالة', 'State');

  final String _ar, _en, _shortAr, _shortEn;
  const ChoiceKey(this._ar, this._en, this._shortAr, this._shortEn);

  String title(bool isArabic) => isArabic ? _ar : _en;

  /// For its button, where nine of them stand together.
  String short(bool isArabic) => isArabic ? _shortAr : _shortEn;

  /// The running share of a machine can be told by these three only.
  bool get splitsTime => this != dept && this != machine && this != kind;
}

class Choices {
  final Map<ChoiceKey, Set<String>> _picked;
  final String search;
  const Choices([this._picked = const {}, this.search = '']);

  Set<String> operator [](ChoiceKey key) => _picked[key] ?? const {};

  Choices pick(ChoiceKey key, Set<String> values) => Choices({..._picked, key: values}, search);
  Choices searching(String text) => Choices(_picked, text);

  bool get isEmpty => search.trim().isEmpty && _picked.values.every((v) => v.isEmpty);

  /// The choices go further than department, machine and type.
  bool get narrows => search.trim().isNotEmpty || ChoiceKey.values.any((k) => k.splitsTime && this[k].isNotEmpty);
}

/// Nobody, or nothing, is on record for it.
const nobody = '-';

class _Facts {
  final Map<ChoiceKey, List<String>> values = {};
  String? text;
}

/// What a value is called, and where the period ends: everything the choices need to know about the page.
class ChoiceContext {
  final bool isArabic;
  final Map<String, String> names;
  final Map<String, String> machineNames;
  final String Function(String code) departmentName;

  /// A department as it can be searched for: in both languages.
  final String Function(String code)? departmentWords;

  /// The end of the period: a repair that ended after it is not yet one of its finished repairs.
  final DateTime? until;

  // A list of thousands is gone through again for every list on the page, so what a stop says is worked out once.
  final Map<StopEvent, _Facts> _worked = Map.identity();

  ChoiceContext({
    required this.isArabic,
    required this.departmentName,
    this.departmentWords,
    this.names = const {},
    this.machineNames = const {},
    this.until,
  });

  String tx(String ar, String en) => isArabic ? ar : en;

  String personName(String id, [String unknown = '']) =>
      id == nobody ? unknown : names[id] ?? tx('اسم مش متاح', 'Name not available');

  /// The names of some people, one after the other.
  String people(Iterable<String> ids) => ids.map(personName).join(tx('، ', ', '));

  /// A fault that was repaired for good inside the period. One that is still on, was refused, or has
  /// nobody's name on it is not.
  bool repaired(StopEvent e) {
    final at = e.repairedAt, end = until;
    return at != null && e.people.isNotEmpty && (end == null || at.isBefore(end));
  }

  /// The shift in which maintenance finished.
  PlantShift? fixedOn(StopEvent e) => repaired(e) ? shiftAt(e.repairedAt!) : null;

  /// The values one stop has for a choice. A stop with two repairers is under both of them.
  List<String> valuesOf(StopEvent e, ChoiceKey key) => (_worked[e] ??= _Facts()).values[key] ??= switch (key) {
        ChoiceKey.dept => [e.department],
        ChoiceKey.machine => [e.machineId],
        ChoiceKey.kind => [e.kind.code],
        ChoiceKey.shift => [shiftOf(e).$1.key],
        ChoiceKey.reporter => [e.reporter ?? nobody],
        ChoiceKey.person => e.crew.isNotEmpty ? e.crew : [if (e.workOrderId != null) nobody],
        ChoiceKey.fixed => [?fixedOn(e)?.key],
        ChoiceKey.cause => [if (e.kind == StopKind.internal) e.title.trim().isEmpty ? nobody : e.title.trim()],
        ChoiceKey.state => [e.endedAt == null ? 'on' : 'over'],
      };

  /// What a value is called on the page.
  String label(ChoiceKey key, String value) => switch (key) {
        ChoiceKey.dept => departmentName(value),
        ChoiceKey.machine => machineNames[value] ?? value,
        ChoiceKey.kind => StopKind.fromCode(value).label(isArabic),
        ChoiceKey.shift || ChoiceKey.fixed => shiftFromKey(value)?.plainName(isArabic) ?? value,
        ChoiceKey.reporter => personName(value, tx('مش متسجّل', 'Not recorded')),
        ChoiceKey.person => personName(value, tx('من غير اسم من الصيانة', 'No maintenance name on it')),
        ChoiceKey.cause => value == nobody ? tx('من غير سبب', 'No cause given') : value,
        ChoiceKey.state => value == 'on' ? tx('لسه واقفة', 'Still stopped') : tx('انتهى', 'Over'),
      };

  /// Every word of the search is somewhere in the stop: its order, machine, department, what happened,
  /// what was done, or who was on it.
  bool _found(StopEvent e, List<String> words) {
    if (words.isEmpty) return true;
    final text = (_worked[e] ??= _Facts()).text ??= searchable([
      e.workOrderCode ?? '', e.code, e.name, (departmentWords ?? departmentName)(e.department), e.department, e.title, e.cause, e.actionTaken,
      e.technician, for (final id in [?e.reporter, ...e.crew]) names[id] ?? '',
    ].join('\n'));
    return words.every(text.contains);
  }

  /// The repairers and then the helpers, by name.
  String crewText(StopEvent e) {
    final helpers = e.helpers.isEmpty ? '' : '${tx('مساعد', 'helper')}: ${people(e.helpers)}';
    return [
      if (e.people.isNotEmpty) people(e.people),
      if (helpers.isNotEmpty) e.people.isEmpty ? helpers : '($helpers)',
    ].join(' ');
  }
}

final _marks = RegExp('[\u0300-\u036f\u064b-\u0655\u0670\u0640]');
final _variants = RegExp('[أإآٱىةؤئ٠-٩]');
const _plain = {'أ': 'ا', 'إ': 'ا', 'آ': 'ا', 'ٱ': 'ا', 'ى': 'ي', 'ة': 'ه', 'ؤ': 'و', 'ئ': 'ي'};

/// Letters that are written in more than one way are one letter to a search.
String searchable(String text) => text.toLowerCase().replaceAll(_marks, '').replaceAllMapped(
    _variants, (m) => _plain[m[0]] ?? '${m[0]!.codeUnitAt(0) - 0x660}');
List<String> searchWords(String text) => searchable(text).split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList();

/// The stops that fit every choice; [except] leaves one choice out, to count what else it could be.
List<StopEvent> pickStops(Iterable<StopEvent> events, Choices choices, ChoiceContext ctx, {ChoiceKey? except}) {
  final words = searchWords(choices.search);
  final active = [for (final k in ChoiceKey.values) if (k != except && choices[k].isNotEmpty) k];
  return [
    for (final e in events)
      if (active.every((k) => ctx.valuesOf(e, k).any(choices[k].contains)) && ctx._found(e, words)) e,
  ];
}

typedef ChoiceOption = ({String value, String label, int count});

/// What one choice could be, each with how many stops it would show next to the other choices. Values that
/// would show none are left out, except those already picked and those in [always].
List<ChoiceOption> optionsOf(Iterable<StopEvent> events, ChoiceKey key, Choices choices, ChoiceContext ctx,
    {Iterable<String> always = const []}) {
  final counts = <String, int>{for (final v in always) v: 0, for (final v in choices[key]) v: 0};
  for (final e in pickStops(events, choices, ctx, except: key)) {
    for (final v in ctx.valuesOf(e, key)) {
      counts[v] = (counts[v] ?? 0) + 1;
    }
  }
  final order = switch (key) {
    ChoiceKey.kind => [for (final k in StopKind.values) k.code],
    ChoiceKey.shift || ChoiceKey.fixed => [for (final s in PlantShift.values) s.key],
    ChoiceKey.state => const ['on', 'over'],
    _ => null,
  };
  final list = [for (final MapEntry(key: v, value: n) in counts.entries) (value: v, label: ctx.label(key, v), count: n)];
  // DR9 comes before DR10.
  String sorted(String label) => label.toLowerCase().replaceAllMapped(RegExp(r'\d+'), (m) => m[0]!.padLeft(8, '0'));
  int last(String value) => value == nobody ? 1 : 0;
  return list
    ..sort((a, b) => order != null
        ? order.indexOf(a.value) - order.indexOf(b.value)
        : last(a.value) != last(b.value)
            ? last(a.value) - last(b.value)
            : sorted(a.label).compareTo(sorted(b.label)));
}

/// Every choice in words, for the top of the files.
List<(ChoiceKey?, String, String)> choicesInWords(Choices choices, ChoiceContext ctx) => [
      for (final k in ChoiceKey.values)
        if (choices[k].isNotEmpty)
          (k, k.title(ctx.isArabic), choices[k].map((v) => ctx.label(k, v)).join(ctx.tx('، ', ', '))),
      if (choices.search.trim().isNotEmpty) (null, ctx.tx('كلمة البحث', 'Search'), choices.search.trim()),
    ];

/// The ways the chosen stops are added up.
enum TotalsBy {
  machine(ChoiceKey.machine),
  shift(ChoiceKey.shift),
  reporter(ChoiceKey.reporter),
  person(ChoiceKey.person);

  final ChoiceKey key;
  const TotalsBy(this.key);
}

typedef StopTotals = ({
  String value,
  String label,

  /// Stops that began with them, or that they were on.
  int count,
  double hours,
  Map<StopKind, int> kinds,

  /// Repairs that were over by the end of the period: of a person those he was on, of a shift those that ended on it.
  int finished,

  /// Hours of repair: of a person his own, of a shift those of the repairs it finished. Null when nobody recorded any.
  double? repair,

  /// Repairs whose hours nobody recorded, left out of `repair`.
  int unknown,

  /// Of a person: how many of them he was a helper on.
  int helped,
});

/// The stops that fit every choice, added up by machine, shift, operator or maintenance person; the one with
/// most hours first, the shifts in the order of the day. A shift or a person that was picked is the only one in
/// its table, with everything it began and everything it finished.
List<StopTotals> stopTotals(
    Iterable<StopEvent> all, Choices choices, TotalsBy by, ReportPeriod period, ChoiceContext ctx) {
  Map<String, List<StopEvent>> gather(List<StopEvent> events, ChoiceKey key) {
    final groups = <String, List<StopEvent>>{};
    for (final e in events) {
      for (final v in ctx.valuesOf(e, key)) {
        groups.putIfAbsent(v, () => []).add(e);
      }
    }
    return groups;
  }

  final byShift = by == TotalsBy.shift, byPerson = by == TotalsBy.person;
  final groups = gather(pickStops(all, choices, ctx, except: byShift ? ChoiceKey.fixed : null), by.key);
  final ended = byShift ? gather(pickStops(all, choices, ctx, except: ChoiceKey.shift), ChoiceKey.fixed) : null;
  final only = byPerson
      ? choices[ChoiceKey.person]
      : byShift
          ? {...choices[ChoiceKey.shift], ...choices[ChoiceKey.fixed]}
          : const <String>{};

  StopTotals row(String value) {
    final own = groups[value] ?? const <StopEvent>[];
    final kinds = <StopKind, int>{};
    for (final e in own) {
      kinds[e.kind] = (kinds[e.kind] ?? 0) + 1;
    }
    // A helper's hours are not written anywhere, so only the repairer's count.
    final repairs = ended != null
        ? ended[value] ?? const <StopEvent>[]
        : [for (final e in own) if (e.people.isNotEmpty && (!byPerson || e.people.contains(value))) e];
    // With people picked the hours are theirs, not those of everyone who was on the fault with them.
    final whose = byPerson ? {value} : choices[ChoiceKey.person];
    double? hoursOf(StopEvent e) {
      if (whose.isEmpty) return e.repairHours;
      final known = [for (final id in whose) ?e.hoursOf(id)];
      return known.isEmpty ? null : known.fold<double>(0, (sum, h) => sum + h);
    }

    final hours = [for (final e in repairs) hoursOf(e)];
    final known = hours.nonNulls;
    return (
      value: value,
      label: ctx.label(by.key, value),
      count: own.length,
      hours: mergedStopHours(own, period.from, period.to),
      kinds: kinds,
      finished: (ended != null ? repairs : own).where(ctx.repaired).length,
      repair: known.isNotEmpty || (ended != null && repairs.isEmpty) ? known.fold<double>(0, (sum, h) => sum + h) : null,
      unknown: [for (final (i, e) in repairs.indexed) if (hours[i] == null && ctx.repaired(e)) e].length,
      helped: byPerson ? own.where((e) => e.helpers.contains(value)).length : 0,
    );
  }

  final rows = [
    for (final value in {...groups.keys, ...?ended?.keys})
      if (only.isEmpty || only.contains(value)) row(value),
  ];
  int last(StopTotals r) => r.value == nobody ? 1 : 0;
  return ranked(rows, (a, b) {
    if (byShift) return a.value.compareTo(b.value);
    if (last(a) != last(b)) return last(a) - last(b);
    final repair = byPerson ? (b.repair ?? 0).compareTo(a.repair ?? 0) : 0;
    if (repair != 0) return repair;
    return b.hours != a.hours ? b.hours.compareTo(a.hours) : b.count - a.count;
  });
}

/// One column of such a table. Null from [value]: nobody recorded it, which is not the same as none.
typedef TotalsColumn = ({String title, bool hours, num? Function(StopTotals row) value});

/// What each of the tables says about its rows. [kinds]: the types that are in the report.
List<TotalsColumn> totalsColumns(TotalsBy by, Iterable<StopKind> kinds, bool isArabic, {bool unknown = false}) {
  String t(String ar, String en) => isArabic ? ar : en;
  TotalsColumn count(String title, num? Function(StopTotals) value) => (title: title, hours: false, value: value);
  TotalsColumn hours(String title, num? Function(StopTotals) value) => (title: title, hours: true, value: value);
  List<TotalsColumn> perKind(Iterable<StopKind> list) =>
      [if (list.length > 1) for (final k in list) count(k.label(isArabic), (r) => r.kinds[k] ?? 0)];
  final noHours = [if (unknown) count(t('منها من غير وقت شغل مسجّل', 'Of them with no recorded hours'), (r) => r.unknown)];
  return switch (by) {
    TotalsBy.person => [
        count(t('أعطال كان عليها', 'Faults they were on'), (r) => r.count),
        count(t('منها خلصت في الفترة', 'Of them finished in the period'), (r) => r.finished),
        hours(t('ساعات شغله في الإصلاح', 'Their hours of repair'), (r) => r.repair),
        ...noHours,
        ...perKind(kinds.where((k) => k != StopKind.internal)),
        count(t('كان مساعد في', 'Helper on'), (r) => r.helped),
      ],
    TotalsBy.shift => [
        count(t('توقفات بدأت فيها', 'Stops that began'), (r) => r.count),
        hours(t('ساعات وقوفها', 'Their stopped hours'), (r) => r.hours),
        ...perKind(kinds),
        count(t('أعطال خلّصتها', 'Repairs it finished'), (r) => r.finished),
        hours(t('ساعات إصلاحها', 'Their hours of repair'), (r) => r.repair),
        ...noHours,
      ],
    _ => [
        count(by == TotalsBy.reporter ? t('توقفات سجّلها', 'Stops they reported') : t('عدد التوقفات', 'Stops'), (r) => r.count),
        hours(t('ساعات الوقوف', 'Stopped hours'), (r) => r.hours),
        ...perKind(kinds),
      ],
  };
}

/// What the numbers of a table mean, where they can be read in two ways.
String totalsNote(TotalsBy by, bool isArabic) {
  final (ar, en) = switch (by) {
    TotalsBy.person => (
        'ساعات الشغل هي الوقت اللي العطل كان معاه وتحت الإصلاح، من غير انتظار قطع الغيار، ولو كان على عطلين في نفس الوقت بيتجمعوا. المساعد بيتعدّ في العطل من غير ساعات، لأن وقته مش بيتسجّل. الشغل والماكينة شغالة جزئي مش محسوب. علامة «—» يعني محدش سجّل وقته.',
        'Hours are the time the fault was theirs and being repaired, without the wait for parts; two faults at the same time are added up. A helper is counted on the fault without hours, as theirs are not recorded. Work while the machine ran in part is not in it. "—" means nobody recorded the time.'
      ),
    TotalsBy.shift => (
        'العطل بيتعدّ على الوردية اللي بدأ فيها، وإصلاحه على الوردية اللي خلّصته حتى لو بدأ قبلها، فكل وردية هنا بكل اللي بدأ فيها وكل اللي خلّصته. اللي رجع يشتغل جزئي بيتعدّ لما إصلاحه يخلص. الأعطال محسوبة بمواعيد الورديات الحالية.',
        "A stop is counted on the shift it began on, its repair on the shift that finished it, even one that began before: each shift with all that began on it and all it finished. A machine that ran in part is counted once its repair is finished. Faults go by today's shift times."
      ),
    TotalsBy.reporter => (
        'المشغّل هنا هو اللي سجّل البلاغ أو التوقف بحسابه.',
        'The operator here is whoever reported or logged the stop with their account.'
      ),
    TotalsBy.machine => ('', ''),
  };
  return isArabic ? ar : en;
}
