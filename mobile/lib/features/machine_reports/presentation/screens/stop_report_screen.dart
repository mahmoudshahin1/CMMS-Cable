import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../core/auth/people_names.dart';
import '../../../../core/departments/department_catalog.dart';
import '../../../../core/design/app_typography.dart';
import '../../../../core/design/cmms_colors.dart';
import '../../../../core/design/components/components.dart';
import '../../../../core/design/tokens.dart';
import '../../../../core/localization/app_strings.dart';
import '../../../../core/scope/department_scope_cubit.dart';
import '../../../../core/widgets/department_chip_bar.dart';
import '../../../../core/widgets/department_names_builder.dart';
import '../../../auth/presentation/cubit/auth_cubit.dart';
import '../../../work_orders/domain/logic/order_rights.dart';
import '../../data/machine_report_repository.dart';
import '../../data/stop_report_file.dart';
import '../../domain/models/machine_report.dart';
import '../../domain/models/report_period.dart';
import '../../domain/models/stop_choices.dart';
import '../../domain/models/stop_event.dart';
import '../../domain/models/stop_sections.dart';
import '../../domain/duration_text.dart';
import '../report_format.dart';
import '../widgets/report_choices.dart';
import '../widgets/report_widgets.dart';
import '../widgets/stop_event_widgets.dart';

enum _View {
  types(null),
  machine(TotalsBy.machine),
  shift(TotalsBy.shift),
  reporter(TotalsBy.reporter),
  person(TotalsBy.person);

  final TotalsBy? by;
  const _View(this.by);

  String label(bool isArabic) => switch (this) {
        types => isArabic ? 'حسب النوع' : 'By type',
        machine => isArabic ? 'حسب الماكينة' : 'By machine',
        shift => isArabic ? 'حسب الوردية' : 'By shift',
        reporter => isArabic ? 'حسب المشغّل' : 'By operator',
        person => isArabic ? 'حسب شخص الصيانة' : 'By maintenance person',
      };
}

/// Each type shows this many of its stops until it is opened on its own.
const _preview = 10;

/// What is on the page: what was loaded, with the choices applied to it.
typedef _Page = ({
  ChoiceContext context,

  /// Only what this report can show: a department out of sight cannot stay picked.
  Choices choices,
  List<String> departments,
  List<MachineReportRow> machineChoices,

  /// The machines of the picked departments and machines.
  MachineReport report,

  /// Every stop there is to pick from, and those that were picked.
  List<StopEvent> all,
  List<StopEvent> shown,
  List<StopSection> sections,
  InternalView internal,
  bool Function(String department) sees,
  String note,
  String limit,
  String scope,
});

/// The engineer's report, top to bottom: which period, what to hold (machine, shift, operator, maintenance
/// person, type…), the result divided by type or added up, and two buttons that send exactly that as Excel or PDF.
class StopReportScreen extends StatefulWidget {
  final MachineReportRepository repository;
  final Future<void> Function(StopReportData data, ReportFormatKind format) share;
  final ReportPeriod? initialPeriod;
  final String? initialDepartment;
  final StopKind? initialKind;
  const StopReportScreen({
    super.key,
    this.repository = const MachineReportRepository(),
    this.share = shareStopReport,
    this.initialPeriod,
    this.initialDepartment,
    this.initialKind,
  });

  @override
  State<StopReportScreen> createState() => _StopReportScreenState();
}

class _StopReportScreenState extends State<StopReportScreen> {
  late ReportPeriod _period = widget.initialPeriod ?? ReportPeriod.of(PeriodKind.month);
  late Choices _choices = Choices({
    ChoiceKey.dept: {?widget.initialDepartment},
    ChoiceKey.kind: {?widget.initialKind?.code},
  });
  final _search = TextEditingController();
  final _scroll = ScrollController();
  Timer? _pause;
  _View _view = _View.types;
  ({MachineReport report, List<StopEvent> events, bool more, Map<String, String> names})? _data;
  bool _failed = false;
  ReportFormatKind? _sharing;

  // Kept between builds, as it remembers what every stop says.
  ChoiceContext? _context;
  Map<String, String> _departmentNames = const {};

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _pause?.cancel();
    _search.dispose();
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final period = _period;
    try {
      final (report, stops) = await (
        widget.repository.report(period.from, period.to),
        widget.repository.reportStops(period.from, period.to),
      ).wait;
      final people = await PeopleNames.instance.lookup({
        for (final e in stops.events) ...[e.reporter, ...e.crew],
        ..._choices[ChoiceKey.reporter],
        ..._choices[ChoiceKey.person],
      });
      if (!mounted || period != _period) return;
      setState(() {
        _data = (
          report: report,
          events: stops.events,
          more: stops.more,
          names: {for (final MapEntry(key: id, value: person) in people.entries) id: person.name},
        );
        _context = null;
        _failed = false;
      });
    } catch (_) {
      if (mounted && period == _period) setState(() => _failed = true);
    }
  }

  void _setPeriod(ReportPeriod period) {
    setState(() {
      _period = period;
      _data = null;
      _failed = false;
    });
    _load();
  }

  void _retry() {
    setState(() => _failed = false);
    _load();
  }

  Future<void> _choosePeriod(PeriodKind kind) async {
    if (kind != PeriodKind.custom) return _setPeriod(ReportPeriod.of(kind));
    final today = DateTime.now();
    final last = _period.lastDay.isAfter(today) ? today : _period.lastDay;
    final range = await showDateRangePicker(
      context: context,
      firstDate: DateTime(today.year - 2),
      lastDate: today,
      initialDateRange: DateTimeRange(start: _period.from, end: last),
      initialEntryMode: DatePickerEntryMode.calendarOnly,
    );
    if (range != null && mounted) _setPeriod(ReportPeriod.days(range.start, range.end));
  }

  void _pick(ChoiceKey key, Set<String> values) => setState(() {
        _choices = _choices.pick(key, values);
        // A machine of a department that is no longer picked goes with it.
        if (key == ChoiceKey.dept && values.isNotEmpty) {
          final there = {for (final r in _data?.report.rows ?? const <MachineReportRow>[]) if (values.contains(r.department)) r.machineId};
          _choices = _choices.pick(ChoiceKey.machine, _choices[ChoiceKey.machine].intersection(there));
        }
      });

  /// Another list begins at its top, next to what was picked.
  void _toTop() {
    if (_scroll.hasClients) _scroll.jumpTo(0);
  }

  /// From a line of one of the totals: its stops alone.
  void _openOnly(ChoiceKey key, String value) {
    setState(() {
      if (key == ChoiceKey.fixed) _choices = _choices.pick(ChoiceKey.shift, const {});
      if (key == ChoiceKey.shift) _choices = _choices.pick(ChoiceKey.fixed, const {});
      _view = _View.types;
    });
    _pick(key, {value});
    _toTop();
  }

  void _clear() {
    _pause?.cancel();
    _search.clear();
    setState(() => _choices = const Choices());
  }

  // A long list takes a moment to draw again, so it waits for a pause in the typing.
  void _typed(String text) {
    _pause?.cancel();
    _pause = Timer(const Duration(milliseconds: 250), _find);
  }

  void _find() {
    _pause?.cancel();
    if (mounted) setState(() => _choices = _choices.searching(_search.text));
  }

  /// Exactly what is on the page, with everything that was picked written at the top.
  Future<void> _share(ReportFormatKind format) async {
    _find();
    setState(() => _sharing = format);
    try {
      // A long report takes a moment of work: first let the button say so.
      await Future<void>.delayed(const Duration(milliseconds: 50));
      if (!mounted) return;
      final page = _look(listen: false);
      if (page == null) return;
      final isAr = context.isArabic;
      await widget.share(
        StopReportData(
          events: page.all,
          choices: page.choices,
          context: page.context,
          machines: page.report,
          period: _period,
          scope: page.scope,
          statusName: (e) => stopStatusLabel(e, isAr),
          internal: page.internal,
          note: page.note,
          seesInternal: page.sees,
          limit: page.limit,
        ),
        format,
      );
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(context.isArabic ? 'الملف متبعتش. حاول تاني.' : 'The file was not sent. Try again.'),
        ));
      }
    } finally {
      if (mounted) setState(() => _sharing = null);
    }
  }

  /// Null until it has loaded. [listen]: only while the page is being built.
  _Page? _look({bool listen = true}) {
    final data = _data;
    if (data == null) return null;
    final isAr = context.isArabic;
    final user = context.read<AuthCubit>().currentUser;
    final showOther = DepartmentScopeCubit.maybeOf(context, listen: listen)?.state ?? false;
    final owned = user?.allDepartmentCodes ?? const <String>[];
    bool mine(String department) => owned.isEmpty || showOther || owned.contains(department.toLowerCase());
    bool sees(String department) => seesDepartmentStops(user, department);

    final scoped = data.report.where((r) => mine(r.department));
    final departments = scoped.departments;
    final all = [for (final e in data.events) if (mine(e.department)) e];
    final names = {for (final d in departments) d: DepartmentCatalog.labelFor(d, isArabic: isAr)};
    if (_context?.isArabic != isAr || !mapEquals(names, _departmentNames)) {
      _departmentNames = names;
      _context = null;
    }
    final ctx = _context ??= ChoiceContext(
      isArabic: isAr,
      names: data.names,
      machineNames: {
        for (final r in data.report.rows) r.machineId: r.name.isEmpty || r.name == r.code ? r.code : '${r.code} · ${r.name}',
      },
      departmentName: (code) => names[code] ?? DepartmentCatalog.labelFor(code, isArabic: isAr),
      departmentWords: (code) => [for (final ar in [true, false]) DepartmentCatalog.labelFor(code, isArabic: ar)].join(' '),
      until: _period.to,
    );

    var choices = _choices.pick(ChoiceKey.dept, _choices[ChoiceKey.dept].intersection({...departments}));
    final picked = choices[ChoiceKey.dept];
    final machineChoices = [for (final r in scoped.rows) if (picked.isEmpty || picked.contains(r.department)) r];
    choices = choices.pick(
        ChoiceKey.machine, choices[ChoiceKey.machine].intersection({for (final r in machineChoices) r.machineId}));
    final machines = choices[ChoiceKey.machine];
    final report = MachineReport([for (final r in machineChoices) if (machines.isEmpty || machines.contains(r.machineId)) r]);

    final internal = InternalView.of(report.departments, sees);
    final anyInternal = all.any((e) => e.kind == StopKind.internal);
    // Internal stops cannot stay picked for whoever is shown none.
    if (internal == InternalView.none && !anyInternal) {
      choices = choices.pick(ChoiceKey.kind, choices[ChoiceKey.kind].difference({StopKind.internal.code}));
    }
    final kinds = {for (final code in choices[ChoiceKey.kind]) StopKind.fromCode(code)};
    final anyKind = pickStops(all, choices, ctx, except: ChoiceKey.kind);
    String say(ChoiceKey key) => choices[key].map((v) => ctx.label(key, v)).join(ctx.tx('، ', ', '));
    return (
      context: ctx,
      choices: choices,
      departments: departments,
      machineChoices: machineChoices,
      report: report,
      all: all,
      shown: kinds.isEmpty ? anyKind : [for (final e in anyKind) if (kinds.contains(e.kind)) e],
      sections: stopSections(anyKind, _period.from, _period.to, internal, picked: kinds),
      internal: internal,
      sees: sees,
      note: internal.note(present: anyInternal || report.split.other >= 0.05, isArabic: isAr),
      limit: data.more ? limitNote(data.events.length, isAr) : '',
      scope: machines.isNotEmpty
          ? say(ChoiceKey.machine)
          : picked.isNotEmpty
              ? say(ChoiceKey.dept)
              : departments.length == 1
                  ? ctx.departmentName(departments.first)
                  : ctx.tx('كل الأقسام', 'All departments'),
    );
  }

  Future<void> _openChoice(ChoiceKey key, _Page page) => showChoiceSheet(
        context,
        title: key.title(context.isArabic),
        options: optionsOf(page.all, key, page.choices, page.context, always: switch (key) {
          ChoiceKey.dept => page.departments,
          ChoiceKey.machine => [for (final r in page.machineChoices) r.machineId],
          _ => const [],
        }),
        picked: page.choices[key],
        onChanged: (values) => _pick(key, values),
      );

  @override
  Widget build(BuildContext context) => DepartmentNamesBuilder(builder: _page);

  Widget _page(BuildContext context) {
    final colors = CmmsColors.of(context);
    final isAr = context.isArabic;
    final page = _look();
    final picked = page?.choices[ChoiceKey.dept] ?? const <String>{};
    final ready = page != null && page.report.rows.isNotEmpty && !_failed && _sharing == null;

    Widget export(ReportFormatKind format) {
      final excel = format == ReportFormatKind.excel;
      return AppButton(
        key: Key(excel ? 'report_share_btn' : 'report_pdf_btn'),
        label: excel ? 'Excel' : 'PDF',
        semanticsLabel: isAr ? 'ابعت التقرير ${excel ? 'Excel' : 'PDF'}' : 'Send the report as ${excel ? 'Excel' : 'PDF'}',
        icon: excel ? Icons.table_chart_outlined : Icons.picture_as_pdf_outlined,
        large: true,
        expanded: true,
        fitLabel: true,
        loading: _sharing == format,
        onPressed: ready ? () => _share(format) : null,
      );
    }

    return Scaffold(
      backgroundColor: colors.bg,
      bottomNavigationBar: StickyActionBar(
        caption: Text(
          isAr ? 'ابعت اللي ظاهر قدامك في ملف:' : 'Send what you see as a file:',
          style: AppText.caption(context, color: colors.inkMuted),
        ),
        primary: export(ReportFormatKind.excel),
        secondary: export(ReportFormatKind.pdf),
      ),
      body: Column(children: [
        ScreenHeader.compact(
          title: isAr ? 'تقرير الأعطال والتوقفات' : 'Breakdowns and stops report',
          subtitle: _periodText(context),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(AppSpace.sm, AppSpace.sm, AppSpace.sm, 0),
          child: SegmentedTabs<PeriodKind>(
            selected: _period.kind,
            onChanged: _choosePeriod,
            items: [
              for (final (kind, label) in [
                (PeriodKind.today, isAr ? 'النهارده' : 'Today'),
                (PeriodKind.week, isAr ? 'الأسبوع' : 'Week'),
                (PeriodKind.month, isAr ? 'الشهر' : 'Month'),
                (PeriodKind.lastMonth, isAr ? 'الشهر اللي فات' : 'Last month'),
                (PeriodKind.custom, isAr ? 'من يوم ليوم' : 'Choose days'),
              ])
                SegmentedTabItem(key: Key('period_${kind.name}'), value: kind, label: label),
            ],
          ),
        ),
        // With two or more picked, their own button in the choices says which.
        if (page != null && page.departments.length > 1 && picked.length < 2)
          DepartmentChipBar(
            availableDepartmentCodes: page.departments,
            selectedDepartmentCode: picked.firstOrNull,
            onDepartmentCodeSelected: (code) => _pick(ChoiceKey.dept, {?code}),
          )
        else
          const SizedBox(height: AppSpace.sm),
        Expanded(
          child: _failed
              ? ErrorView(
                  message: isAr ? 'مفيش اتصال. حاول تاني.' : 'No connection. Try again.',
                  onRetry: _retry,
                )
              : page == null
                  ? const LoadingView(itemCount: 4)
                  : page.report.rows.isEmpty
                      ? EmptyView(icon: Icons.bar_chart_rounded, title: isAr ? 'مفيش بيانات' : 'No data')
                      : RefreshIndicator(onRefresh: _load, child: _body(context, page)),
        ),
      ]),
    );
  }

  String _periodText(BuildContext context) {
    final first = _period.from;
    final last = _period.lastDay;
    if (first == last) return '${context.dayName(first)} ${first.year}';
    return '${context.dayName(first)} – ${context.dayName(last)} ${last.year}';
  }

  Widget _body(BuildContext context, _Page page) {
    final colors = CmmsColors.of(context);
    final isAr = context.isArabic;
    final from = _period.from, to = _period.to;
    final ctx = page.context, choices = page.choices, report = page.report, sections = page.sections;
    final limit = page.limit, note = page.note;
    final muted = AppText.caption(context, color: colors.inkMuted);
    final kinds = {for (final code in choices[ChoiceKey.kind]) StopKind.fromCode(code)};
    final picked = [for (final s in sections) if (kinds.isEmpty || kinds.contains(s.kind)) s];
    final narrowed = choices.narrows;
    final showDepartment = page.departments.length > 1 && choices[ChoiceKey.dept].length != 1;
    final unexplained = _period.reachesToday && !narrowed && kinds.isEmpty ? report.unexplained : const <MachineReportRow>[];

    String people(StopEvent e) => [
          if (e.reporter case final id?) '${e.kind == StopKind.internal ? ctx.tx('سجّله', 'Logged by') : ctx.tx('بلّغ', 'Reported by')}: ${ctx.personName(id)}',
          if (e.crew.isNotEmpty) '${ctx.tx('الصيانة', 'Maintenance')}: ${ctx.crewText(e)}',
          if (e.repairHours case final h? when e.people.isNotEmpty) '${ctx.tx('الإصلاح', 'Repair')}: ${hoursText(h, isAr)}',
        ].join(' · ');

    final head = <Widget>[
      AppSearchField(
        key: const Key('report_search'),
        controller: _search,
        hintText: isAr ? 'ماكينة، كود أمر، عطل، سبب، أو اسم شخص' : 'Machine, order, fault, cause or a name',
        onChanged: _typed,
      ),
      ChoiceButtons(
        keys: [
          for (final key in ChoiceKey.values)
            if (switch (key) {
              ChoiceKey.dept => page.departments.length > 1,
              ChoiceKey.machine => true,
              _ => choices[key].isNotEmpty || page.all.any((e) => ctx.valuesOf(e, key).isNotEmpty),
            })
              key,
        ],
        choices: choices,
        label: ctx.label,
        onOpen: (key) => _openChoice(key, page),
        onClear: (key) => _pick(key, const {}),
        onClearAll: choices.isEmpty ? null : _clear,
      ),
      if (limit.isNotEmpty)
        Text(limit, key: const Key('report_limited'), style: AppText.caption(context, color: colors.warning)),
      IntrinsicHeight(
        child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          for (final s in sections) ...[
            if (s != sections.first) const SizedBox(width: AppSpace.xs),
            Expanded(
              child: StopKindTile(
                key: Key('kind_${s.kind.name}'),
                kind: s.kind,
                count: s.events.length,
                hours: s.hours,
                selected: kinds.contains(s.kind),
                onTap: () => _pick(ChoiceKey.kind, kinds.length == 1 && kinds.contains(s.kind) ? const {} : {s.kind.code}),
              ),
            ),
          ],
        ]),
      ),
      if (narrowed)
        Text(
          isAr
              ? 'نسبة التشغيل بتظهر لما الاختيار يبقى بالقسم أو الماكينة أو النوع بس، لأنها مش بتتقسم على وردية أو شخص.'
              : 'The running share is shown when you pick by department, machine or type only; it cannot be divided by shift or person.',
          key: const Key('report_narrowed'),
          style: muted,
        )
      else
        RunSummaryCard(
          report: report,
          title: page.scope,
          hideInternal: page.internal == InternalView.none && report.split.other < 0.05,
        ),
      SectionHeader(
        title: kinds.isEmpty
            ? (isAr ? 'كل الأعطال والتوقفات' : 'All breakdowns and stops')
            : [for (final s in picked) s.kind.label(isAr)].join(isAr ? '، ' : ', '),
        actionLabel: kinds.isEmpty ? null : (isAr ? 'عرض الكل' : 'Show all'),
        onAction: kinds.isEmpty ? null : () => _pick(ChoiceKey.kind, const {}),
      ),
      SegmentedTabs<_View>(
        selected: _view,
        onChanged: (v) => setState(() => _view = v),
        items: [
          for (final v in _View.values)
            SegmentedTabItem(
              key: Key('report_view_${v.name}'),
              value: v,
              label: v.label(isAr),
              count: v == _View.types ? page.shown.length : null,
            ),
        ],
      ),
    ];
    // Built only as they are scrolled to: a month can hold thousands of stops.
    final rows = <Widget Function()>[
      if (_view.by case final by?)
        ..._totals(context, page, by, picked)
      else
        for (final s in picked) ...[
          () => StopSectionHead(
                key: Key('section_${s.kind.name}'),
                section: s,
                from: from,
                to: to,
                note: s.kind == StopKind.internal ? note : '',
                limited: limit.isNotEmpty,
                narrowed: !choices.isEmpty,
              ),
          for (final e in kinds.length == 1 ? s.events : s.events.take(_preview))
            () => StopEventRow(event: e, showDepartment: showDepartment, people: people(e), from: from),
          if (kinds.length != 1 && s.events.length > _preview)
            () => AppButton(
                  key: Key('section_all_${s.kind.name}'),
                  label: isAr ? 'اعرض الكل (${s.events.length})' : 'Show all ${s.events.length}',
                  variant: AppButtonVariant.text,
                  onPressed: () {
                    _pick(ChoiceKey.kind, {s.kind.code});
                    _toTop();
                  },
                ),
        ],
    ];
    final tail = <Widget>[
      if (unexplained.isNotEmpty)
        MachineCodesFold(
          icon: Icons.warning_amber_rounded,
          tone: colors.warning,
          title: isAr ? 'واقفة دلوقتي من غير بلاغ' : 'Stopped now without a report',
          note: isAr ? 'ساعات وقوفها مش محسوبة' : 'Their stopped hours are not counted',
          rows: unexplained,
        ),
      ReportFootnote(more: [overlapNote(isAr), if (note.isNotEmpty) note].join(' ')),
    ];

    return ListView.builder(
      controller: _scroll,
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(AppSpace.sm, AppSpace.xxs, AppSpace.sm, AppSpace.lg),
      itemCount: head.length + rows.length + tail.length,
      itemBuilder: (context, i) {
        final row = i - head.length;
        final child = row < 0
            ? head[i]
            : row < rows.length
                ? rows[row]()
                : tail[row - rows.length];
        return Padding(padding: const EdgeInsets.only(bottom: AppSpace.xs), child: child);
      },
    );
  }

  /// The chosen stops added up by machine, shift, operator or maintenance person.
  List<Widget Function()> _totals(BuildContext context, _Page page, TotalsBy by, List<StopSection> picked) {
    final colors = CmmsColors.of(context);
    final isAr = context.isArabic;
    final note = [
      if (!page.choices.isEmpty) isAr ? 'الأرقام دي للي اخترته فوق بس.' : 'These numbers cover only what you picked above.',
      if (totalsNote(by, isAr) case final text when text.isNotEmpty) text,
    ].join(' ');
    final List<Widget Function()> rows;
    if (by == TotalsBy.machine) {
      final byMachine = <String, List<StopEvent>>{};
      for (final e in page.shown) {
        byMachine.putIfAbsent(e.machineId, () => []).add(e);
      }
      final machines = ranked([
        for (final list in byMachine.values) (stops: list, hours: mergedStopHours(list, _period.from, _period.to)),
      ], (a, b) => b.hours.compareTo(a.hours));
      rows = [
        for (final m in machines)
          () => MachineStopsRow(
                stops: m.stops,
                hours: m.hours,
                // With something picked, its stops that fit are what was asked for.
                onTap: !page.choices.narrows && page.choices[ChoiceKey.kind].isEmpty ? null : () => _openOnly(ChoiceKey.machine, m.stops.first.machineId),
              ),
      ];
    } else {
      final totals = stopTotals(page.all, page.choices, by, _period, page.context);
      final columns = totalsColumns(
        by,
        [
          for (final k in StopKind.values)
            if (picked.any((s) => s.kind == k) || totals.any((r) => r.kinds.containsKey(k))) k,
        ],
        isAr,
        unknown: totals.any((r) => r.unknown > 0),
      );
      rows = [
        for (final r in totals)
          () => StopTotalsCard(key: Key('total_${r.value}'), by: by, row: r, columns: columns, onOpen: _openOnly),
      ];
    }
    return [
      if (note.isNotEmpty) () => Text(note, style: AppText.caption(context, color: colors.inkMuted)),
      if (rows.isEmpty)
        () => AppCard(
              child: EmptyView(
                compact: true,
                icon: Icons.check_circle_outline_rounded,
                title: page.limit.isNotEmpty
                    ? (isAr ? 'مفيش في الجزء المعروض من التوقفات' : 'None in the part of the stops shown')
                    : by == TotalsBy.person
                        ? (isAr ? 'مفيش حد من الصيانة على التوقفات دي' : 'Nobody from maintenance was on these stops')
                        : page.choices.isEmpty
                            ? (isAr ? 'مفيش توقفات متسجلة في الفترة دي' : 'No stops were recorded in this period')
                            : (isAr ? 'مفيش توقفات بالاختيارات دي' : 'No stops with these choices'),
              ),
            ),
      ...rows,
    ];
  }
}
