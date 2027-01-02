import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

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
import '../../domain/models/stop_event.dart';
import '../../domain/models/stop_sections.dart';
import '../report_format.dart';
import '../widgets/report_widgets.dart';
import '../widgets/stop_event_widgets.dart';

enum _View { types, machines }

/// Each type shows this many of its stops until it is opened on its own.
const _preview = 10;

/// The engineer's report, top to bottom: which period, which department, the result
/// divided by type of stop, and one button that sends it as an Excel file.
class StopReportScreen extends StatefulWidget {
  final MachineReportRepository repository;
  final Future<void> Function(StopReportData) share;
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
  late String? _department = widget.initialDepartment;
  late StopKind? _kind = widget.initialKind;
  _View _view = _View.types;
  ({MachineReport report, List<StopEvent> events, bool more})? _data;
  bool _failed = false;
  bool _sharing = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final period = _period;
    try {
      final (report, stops) = await (
        widget.repository.report(period.from, period.to),
        widget.repository.reportStops(period.from, period.to),
      ).wait;
      if (!mounted || period != _period) return;
      setState(() {
        _data = (report: report, events: stops.events, more: stops.more);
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

  Future<void> _share(StopReportData data) async {
    setState(() => _sharing = true);
    try {
      await widget.share(data);
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(context.isArabic ? 'الملف متبعتش. حاول تاني.' : 'The file was not sent. Try again.'),
        ));
      }
    } finally {
      if (mounted) setState(() => _sharing = false);
    }
  }

  @override
  Widget build(BuildContext context) => DepartmentNamesBuilder(builder: _page);

  Widget _page(BuildContext context) {
    final colors = CmmsColors.of(context);
    final isAr = context.isArabic;
    final showOther = DepartmentScopeCubit.maybeOf(context)?.state ?? false;
    final user = context.read<AuthCubit>().currentUser;
    final owned = user?.allDepartmentCodes ?? const <String>[];
    bool mine(String department) => owned.isEmpty || showOther || owned.contains(department.toLowerCase());

    final all = _data?.report.where((r) => mine(r.department));
    final departments = all?.departments ?? const <String>[];
    final department = departments.contains(_department) ? _department : null;
    final report = all?.ofDepartment(department);
    final events = [
      ...?_data?.events.where((e) => mine(e.department) && (department == null || e.department == department)),
    ];
    bool sees(String department) => seesDepartmentStops(user, department);
    final internal = InternalView.of(report?.departments ?? const [], sees);
    final note = internal.note(
      present: events.any((e) => e.kind == StopKind.internal) || (report?.split.other ?? 0) >= 0.05,
      isArabic: isAr,
    );
    final sections = stopSections(events, _period.from, _period.to, internal);
    // A type the report has nothing to show for cannot stay chosen.
    final kind = sections.any((s) => s.kind == _kind) ? _kind : null;
    final shown = kind == null ? events : events.where((e) => e.kind == kind).toList();
    final limit = (_data?.more ?? false) ? limitNote(_data!.events.length, isAr) : '';
    final departmentText = department == null
        ? (isAr ? 'كل الأقسام' : 'All departments')
        : DepartmentCatalog.labelFor(department, isArabic: isAr);

    return Scaffold(
      backgroundColor: colors.bg,
      bottomNavigationBar: StickyActionBar(
        primary: AppButton.primary(
          key: const Key('report_share_btn'),
          label: isAr ? 'ابعت التقرير (Excel)' : 'Send report (Excel)',
          icon: Icons.ios_share_rounded,
          large: true,
          expanded: true,
          loading: _sharing,
          onPressed: _sharing || report == null || _failed
              ? null
              : () => _share(StopReportData(
                    events: shown,
                    kind: kind,
                    internal: internal,
                    note: note,
                    seesInternal: sees,
                    limit: limit,
                    machines: kind == null ? report : report.where((r) => shown.any((e) => e.machineId == r.machineId)),
                    period: _period,
                    scope: '$departmentText · ${kind?.label(isAr) ?? (isAr ? 'كل الأنواع' : 'All types')}',
                    isArabic: isAr,
                    departmentName: (code) => DepartmentCatalog.labelFor(code, isArabic: isAr),
                    statusName: (e) => stopStatusLabel(e, isAr),
                  )),
        ),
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
        if (departments.length > 1)
          DepartmentChipBar(
            availableDepartmentCodes: departments,
            selectedDepartmentCode: department,
            onDepartmentCodeSelected: (code) => setState(() => _department = code),
          )
        else
          const SizedBox(height: AppSpace.sm),
        Expanded(
          child: _failed
              ? ErrorView(
                  message: isAr ? 'مفيش اتصال. حاول تاني.' : 'No connection. Try again.',
                  onRetry: _retry,
                )
              : report == null
                  ? const LoadingView(itemCount: 4)
                  : report.rows.isEmpty
                      ? EmptyView(icon: Icons.bar_chart_rounded, title: isAr ? 'مفيش بيانات' : 'No data')
                      : RefreshIndicator(
                          onRefresh: _load,
                          child: _body(
                            context,
                            report: report,
                            sections: sections,
                            kind: kind,
                            shown: shown,
                            hideInternal: internal == InternalView.none && report.split.other < 0.05,
                            note: note,
                            limit: limit,
                            title: departmentText,
                            showDepartment: department == null,
                          ),
                        ),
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

  Widget _body(
    BuildContext context, {
    required MachineReport report,
    required List<StopSection> sections,
    required StopKind? kind,
    required List<StopEvent> shown,
    required bool hideInternal,
    required String note,
    required String limit,
    required String title,
    required bool showDepartment,
  }) {
    final colors = CmmsColors.of(context);
    final isAr = context.isArabic;
    final from = _period.from, to = _period.to;

    final byMachine = <String, List<StopEvent>>{};
    for (final e in shown) {
      byMachine.putIfAbsent(e.machineId, () => []).add(e);
    }
    final machines = [
      for (final list in byMachine.values) (stops: list, hours: mergedStopHours(list, from, to)),
    ]..sort((a, b) => b.hours.compareTo(a.hours));
    final unexplained = _period.reachesToday && kind == null ? report.unexplained : const <MachineReportRow>[];

    final head = <Widget>[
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
                selected: kind == s.kind,
                onTap: () => setState(() => _kind = kind == s.kind ? null : s.kind),
              ),
            ),
          ],
        ]),
      ),
      RunSummaryCard(report: report, title: title, hideInternal: hideInternal),
      SectionHeader(
        title: kind?.label(isAr) ?? (isAr ? 'كل الأعطال والتوقفات' : 'All breakdowns and stops'),
        actionLabel: kind == null ? null : (isAr ? 'عرض الكل' : 'Show all'),
        onAction: kind == null ? null : () => setState(() => _kind = null),
      ),
      SegmentedTabs<_View>(
        selected: _view,
        scrollable: false,
        onChanged: (v) => setState(() => _view = v),
        items: [
          SegmentedTabItem(
            key: const Key('report_view_types'),
            value: _View.types,
            label: isAr ? 'حسب النوع' : 'By type',
            count: shown.length,
          ),
          SegmentedTabItem(
            key: const Key('report_view_machines'),
            value: _View.machines,
            label: isAr ? 'حسب الماكينة' : 'By machine',
            count: machines.length,
          ),
        ],
      ),
    ];
    // Built only as they are scrolled to: a month can hold thousands of stops.
    final rows = <Widget Function()>[
      if (_view == _View.types)
        for (final s in sections)
          if (kind == null || s.kind == kind) ...[
            () => StopSectionHead(
                  key: Key('section_${s.kind.name}'),
                  section: s,
                  from: from,
                  to: to,
                  note: s.kind == StopKind.internal ? note : '',
                  limited: limit.isNotEmpty,
                ),
            for (final e in kind == null ? s.events.take(_preview) : s.events)
              () => StopEventRow(event: e, showDepartment: showDepartment),
            if (kind == null && s.events.length > _preview)
              () => AppButton(
                    key: Key('section_all_${s.kind.name}'),
                    label: isAr ? 'اعرض الكل (${s.events.length})' : 'Show all ${s.events.length}',
                    variant: AppButtonVariant.text,
                    onPressed: () => setState(() => _kind = s.kind),
                  ),
          ],
      if (_view == _View.machines) ...[
        if (machines.isEmpty)
          () => AppCard(
                child: EmptyView(
                  compact: true,
                  icon: Icons.check_circle_outline_rounded,
                  title: isAr ? 'مفيش توقفات متسجلة في الفترة دي' : 'No stops were recorded in this period',
                ),
              ),
        for (final m in machines) () => MachineStopsRow(stops: m.stops, hours: m.hours),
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
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(AppSpace.sm, 0, AppSpace.sm, AppSpace.lg),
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
}
