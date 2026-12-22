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
import '../../data/machine_report_repository.dart';
import '../../data/stop_report_file.dart';
import '../../domain/models/machine_report.dart';
import '../../domain/models/report_period.dart';
import '../../domain/models/stop_event.dart';
import '../report_format.dart';
import '../widgets/report_widgets.dart';
import '../widgets/stop_event_widgets.dart';

enum _View { events, machines }

/// The engineer's report, top to bottom: which period, which department, which
/// type of stop, the result, and one button that sends it as an Excel file.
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
  _View _view = _View.events;
  ({MachineReport report, List<StopEvent> events})? _data;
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
      final (report, events) = await (
        widget.repository.report(period.from, period.to),
        widget.repository.stopEvents(period.from, period.to),
      ).wait;
      if (!mounted || period != _period) return;
      setState(() {
        _data = (report: report, events: events);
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
    final owned = context.read<AuthCubit>().currentUser?.allDepartmentCodes ?? const <String>[];
    bool mine(String department) => owned.isEmpty || showOther || owned.contains(department.toLowerCase());

    final all = _data?.report.where((r) => mine(r.department));
    final departments = all?.departments ?? const <String>[];
    final department = departments.contains(_department) ? _department : null;
    final report = all?.ofDepartment(department);
    final events = [
      ...?_data?.events.where((e) => mine(e.department) && (department == null || e.department == department)),
    ];
    final shown = _kind == null ? events : events.where((e) => e.kind == _kind).toList();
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
                    machines: _kind == null ? report : report.where((r) => shown.any((e) => e.machineId == r.machineId)),
                    period: _period,
                    scope: '$departmentText · ${_kind?.label(isAr) ?? (isAr ? 'كل الأنواع' : 'All types')}',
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
                          child: _body(context, report, events, shown, departmentText, department == null),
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

  Widget _body(BuildContext context, MachineReport report, List<StopEvent> events, List<StopEvent> shown,
      String departmentText, bool showDepartment) {
    final colors = CmmsColors.of(context);
    final isAr = context.isArabic;
    double hoursOf(Iterable<StopEvent> list) => mergedStopHours(list, _period.from, _period.to);

    final kinds = [
      for (final k in StopKind.values)
        if (k != StopKind.unspecified || events.any((e) => e.kind == k)) k,
    ];
    final byMachine = <String, List<StopEvent>>{};
    for (final e in shown) {
      byMachine.putIfAbsent(e.machineId, () => []).add(e);
    }
    final machines = [
      for (final list in byMachine.values) (sample: list.first, count: list.length, hours: hoursOf(list)),
    ]..sort((a, b) => b.hours.compareTo(a.hours));
    final unexplained = _period.reachesToday && _kind == null ? report.unexplained : const <MachineReportRow>[];

    final head = <Widget>[
      IntrinsicHeight(
        child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          for (final k in kinds) ...[
            if (k != kinds.first) const SizedBox(width: AppSpace.xs),
            Expanded(
              child: StopKindTile(
                key: Key('kind_${k.name}'),
                kind: k,
                count: events.where((e) => e.kind == k).length,
                hours: hoursOf(events.where((e) => e.kind == k)),
                selected: _kind == k,
                onTap: () => setState(() => _kind = _kind == k ? null : k),
              ),
            ),
          ],
        ]),
      ),
      RunSummaryCard(report: report, title: departmentText),
      SectionHeader(
        title: _kind?.label(isAr) ?? (isAr ? 'كل الأعطال والتوقفات' : 'All breakdowns and stops'),
        actionLabel: _kind == null ? null : (isAr ? 'عرض الكل' : 'Show all'),
        onAction: _kind == null ? null : () => setState(() => _kind = null),
      ),
      SegmentedTabs<_View>(
        selected: _view,
        scrollable: false,
        onChanged: (v) => setState(() => _view = v),
        items: [
          SegmentedTabItem(
            key: const Key('report_view_events'),
            value: _View.events,
            label: isAr ? 'واحد واحد' : 'One by one',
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
      if (shown.isEmpty)
        AppCard(
          child: EmptyView(
            compact: true,
            icon: Icons.check_circle_outline_rounded,
            title: isAr ? 'مفيش توقفات متسجلة في الفترة دي' : 'No stops were recorded in this period',
          ),
        ),
      if (_data!.events.length >= MachineReportRepository.eventLimit)
        Text(
          isAr
              ? 'معروض آخر ${MachineReportRepository.eventLimit} توقف بس. اختار فترة أقصر علشان تشوف الكل.'
              : 'Only the latest ${MachineReportRepository.eventLimit} stops are shown. Choose a shorter period to see all.',
          style: AppText.caption(context, color: colors.warning),
        ),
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
      const ReportFootnote(),
    ];
    final rows = _view == _View.events ? shown.length : machines.length;

    return ListView.builder(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(AppSpace.sm, 0, AppSpace.sm, AppSpace.lg),
      itemCount: head.length + rows + tail.length,
      itemBuilder: (context, i) {
        final Widget child;
        if (i < head.length) {
          child = head[i];
        } else if (i < head.length + rows) {
          final r = i - head.length;
          child = _view == _View.events
              ? StopEventRow(event: shown[r], showDepartment: showDepartment)
              : MachineStopsRow(sample: machines[r].sample, count: machines[r].count, hours: machines[r].hours);
        } else {
          child = tail[i - head.length - rows];
        }
        return Padding(padding: const EdgeInsets.only(bottom: AppSpace.xs), child: child);
      },
    );
  }
}
