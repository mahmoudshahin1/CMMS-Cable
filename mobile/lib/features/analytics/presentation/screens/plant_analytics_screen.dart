import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../core/departments/department_catalog.dart';
import '../../../../core/design/app_typography.dart';
import '../../../../core/design/cmms_colors.dart';
import '../../../../core/design/components/components.dart';
import '../../../../core/design/tokens.dart';
import '../../../../core/localization/app_strings.dart';
import '../../../../core/scope/department_scope_cubit.dart';
import '../../../../core/scope/department_scope_toggle.dart';
import '../../../../core/widgets/department_chip_bar.dart';
import '../../../../core/widgets/department_names_builder.dart';
import '../../../assets/presentation/screens/machine_list_screen.dart';
import '../../../auth/domain/models/user_model.dart';
import '../../../auth/presentation/cubit/auth_cubit.dart';
import '../../../auth/presentation/cubit/auth_state.dart';
import '../../../machine_reports/data/machine_report_repository.dart';
import '../../../machine_reports/domain/models/machine_report.dart';
import '../../../machine_reports/domain/models/report_period.dart';
import '../../../machine_reports/domain/models/stop_event.dart';
import '../../../machine_reports/presentation/report_format.dart';
import '../../../machine_reports/presentation/screens/stop_report_screen.dart';
import '../../../machine_reports/presentation/widgets/hours_bar.dart';
import '../../../machine_reports/presentation/widgets/report_widgets.dart';
import '../../../machine_reports/presentation/widgets/stop_trend_chart.dart';

/// Where the plant stops, for how long and why, over the last 7, 30 or 90 days.
///
/// Every number comes from recorded breakdowns and stops. An average with
/// nothing behind it shows a dash instead of a guess.
class PlantAnalyticsScreen extends StatefulWidget {
  final MachineReportRepository repository;
  const PlantAnalyticsScreen({super.key, this.repository = const MachineReportRepository()});

  @override
  State<PlantAnalyticsScreen> createState() => _PlantAnalyticsScreenState();
}

class _PlantAnalyticsScreenState extends State<PlantAnalyticsScreen> {
  static const _periods = [7, 30, 90];
  static const _topMachines = 5;

  int _days = 30;
  String? _department;
  ({DateTime from, DateTime to, MachineReport report, List<StopDay> days})? _data;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final period = _days;
    final to = DateTime.now();
    final from = DateTime(to.year, to.month, to.day - period + 1);
    try {
      final (report, days) = await (
        widget.repository.report(from, to),
        widget.repository.stopDays(from, to),
      ).wait;
      if (!mounted || period != _days) return;
      setState(() {
        _data = (from: from, to: to, report: report, days: days);
        _failed = false;
      });
    } catch (_) {
      if (mounted && period == _days) setState(() => _failed = true);
    }
  }

  void _setPeriod(int days) {
    if (days == _days) return;
    setState(() {
      _days = days;
      _data = null;
      _failed = false;
    });
    _load();
  }

  void _retry() {
    setState(() => _failed = false);
    _load();
  }

  @override
  Widget build(BuildContext context) {
    final colors = CmmsColors.of(context);
    final isAr = context.isArabic;
    final auth = context.watch<AuthCubit>().state;
    final user = auth is Authenticated ? auth.user : null;
    final showOther = DepartmentScopeCubit.maybeOf(context)?.state ?? false;
    final data = _data;
    final all = data?.report.where((r) => _inScope(user, r.department, showOther));

    return Scaffold(
      backgroundColor: colors.bg,
      body: Column(children: [
        ScreenHeader.compact(title: isAr ? 'التحليلات' : 'Analytics'),
        Padding(
          padding: const EdgeInsets.fromLTRB(AppSpace.sm, AppSpace.sm, AppSpace.sm, 0),
          child: SegmentedTabs<int>(
            selected: _days,
            onChanged: _setPeriod,
            items: [
              for (final p in _periods) SegmentedTabItem(value: p, label: isAr ? '$p يوم' : '$p days'),
            ],
          ),
        ),
        Expanded(
          child: _failed
              ? ErrorView(
                  message: isAr ? 'مفيش اتصال. حاول تاني.' : 'No connection. Try again.',
                  onRetry: _retry,
                )
              : all == null
                  ? const LoadingView(itemCount: 4)
                  : RefreshIndicator(
                      onRefresh: _load,
                      child: DepartmentNamesBuilder(builder: (context) => _body(
                        context,
                        all,
                        StopDay.fill(
                          data!.days.where((d) =>
                              _inScope(user, d.department, showOther) &&
                              (_department == null || d.department == _department)),
                          data.from,
                          data.to,
                        ),
                      )),
                    ),
        ),
      ]),
    );
  }

  /// People with departments of their own see those, unless they ask for the rest.
  bool _inScope(UserModel? user, String department, bool showOther) {
    final owned = user?.allDepartmentCodes ?? const <String>[];
    return owned.isEmpty || showOther || owned.contains(department);
  }

  Widget _body(BuildContext context, MachineReport all, List<StopDay> days) {
    final isAr = context.isArabic;
    final departments = all.departments;
    final department = departments.contains(_department) ? _department : null;
    final report = all.ofDepartment(department);
    final manyShown = department == null && departments.length > 1;

    final data = _data!;
    void openReport([StopKind? kind]) => Navigator.of(context).push(MaterialPageRoute(
          builder: (_) => StopReportScreen(
            repository: widget.repository,
            initialPeriod: ReportPeriod.days(data.from, data.to),
            initialDepartment: department,
            initialKind: kind,
          ),
        ));

    final cards = report.rows.isEmpty
        ? [
            EmptyView(
              icon: Icons.bar_chart_rounded,
              title: isAr ? 'مفيش بيانات للعرض' : 'Nothing to show',
            ),
          ]
        : [
            RunSummaryCard(
              report: report,
              title: department == null
                  ? (isAr ? 'كل الماكينات' : 'All machines')
                  : DepartmentCatalog.labelFor(department, isArabic: isAr),
            ),
            _Facts(report: report, onBreakdowns: () => openReport()),
            _ChartCard(
              title: isAr ? 'ساعات الوقوف كل يوم' : 'Stopped hours per day',
              child: days.every((d) => d.total <= 0)
                  ? _Nothing(isAr ? 'مفيش توقفات متسجلة في الفترة دي.' : 'No stops were recorded in this period.')
                  : StopTrendChart(days: days),
            ),
            if (departments.length > 1) _DepartmentRanking(
              report: all,
              selected: department,
              onSelected: (code) => setState(() => _department = code == _department ? null : code),
            ),
            _ChartCard(
              title: isAr ? 'نوع الأعطال' : 'Breakdown types',
              child: report.breakdowns == 0
                  ? _Nothing(isAr ? 'مفيش بلاغات أعطال في الفترة دي.' : 'No breakdowns in this period.')
                  : _RankedBars(
                    onTap: (i) => openReport(const [
                      StopKind.mechanical, StopKind.electrical, StopKind.both, StopKind.unspecified,
                    ][i]),
                    items: [
                      (label: isAr ? 'ميكانيكا' : 'Mechanical', value: report.mechanical.toDouble()),
                      (label: isAr ? 'كهرباء' : 'Electrical', value: report.electrical.toDouble()),
                      (label: isAr ? 'ميكانيكا وكهرباء' : 'Both', value: report.both.toDouble()),
                      (label: isAr ? 'النوع مش متحدد' : 'Type not set', value: report.unspecified.toDouble()),
                    ]),
            ),
            ReportListCard(
              title: isAr ? 'أكتر ماكينات وقفت' : 'Most stopped machines',
              emptyText: isAr ? 'مفيش ماكينة وقفت في الفترة دي.' : 'No machine stopped in this period.',
              children: [
                for (final r in report.stopped.take(_topMachines))
                  StoppedMachineRow(row: r, showDepartment: manyShown),
              ],
            ),
          ];

    return SingleChildScrollView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.only(bottom: AppSpace.lg),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        const SizedBox(height: AppSpace.xxs),
        const DepartmentScopeToggle(padding: EdgeInsets.symmetric(horizontal: AppSpace.sm)),
        if (departments.length > 1)
          DepartmentChipBar(
            availableDepartmentCodes: departments,
            selectedDepartmentCode: department,
            onDepartmentCodeSelected: (code) => setState(() => _department = code),
          )
        else
          const SizedBox(height: AppSpace.xs),
        for (var i = 0; i < cards.length; i++)
          Padding(
            padding: const EdgeInsets.fromLTRB(AppSpace.sm, 0, AppSpace.sm, AppSpace.sm),
            child: AppEntrance(index: i, child: cards[i]),
          ),
        const Padding(
          padding: EdgeInsets.symmetric(horizontal: AppSpace.sm),
          child: ReportFootnote(),
        ),
      ]),
    );
  }
}

/// Four plain numbers next to the headline.
class _Facts extends StatelessWidget {
  final MachineReport report;
  final VoidCallback onBreakdowns;
  const _Facts({required this.report, required this.onBreakdowns});

  @override
  Widget build(BuildContext context) {
    final colors = CmmsColors.of(context);
    final isAr = context.isArabic;
    final repair = report.repairHours;
    final between = report.hoursBetween;
    Widget pair(Widget a, Widget b) => IntrinsicHeight(
          child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Expanded(child: a),
            const SizedBox(width: AppSpace.xs),
            Expanded(child: b),
          ]),
        );
    return Column(children: [
      pair(
        StatTile(
          value: '${report.stoppedNow}',
          label: isAr ? 'واقفة دلوقتي' : 'Stopped now',
          icon: Icons.warning_amber_rounded,
          tone: colors.danger,
          onTap: () {
            final ids = {for (final r in report.rows) if (r.isStoppedNow) r.machineId};
            Navigator.of(context).push(MaterialPageRoute(
              builder: (_) => MachineListScreen(
                title: isAr ? 'واقفة دلوقتي' : 'Stopped now',
                where: (m) => ids.contains(m.id),
              ),
            ));
          },
        ),
        StatTile(
          value: '${report.breakdowns}',
          label: isAr ? 'بلاغات أعطال' : 'Breakdowns',
          icon: Icons.build_circle_outlined,
          tone: colors.warning,
          onTap: onBreakdowns,
        ),
      ),
      const SizedBox(height: AppSpace.xs),
      pair(
        StatTile(
          value: repair == null ? '—' : context.duration(repair),
          label: repair == null
              ? (isAr ? 'مفيش عطل اتقفل لسه' : 'No breakdown closed yet')
              : (isAr ? 'متوسط مدة العطل' : 'Average breakdown time'),
          icon: Icons.timer_outlined,
        ),
        StatTile(
          value: between == null ? '—' : context.duration(between),
          label: between == null
              ? (isAr ? 'مفيش أعطال في الفترة' : 'No breakdowns')
              : (isAr ? 'تشغيل بين كل عطلين' : 'Run between breakdowns'),
          icon: Icons.autorenew_rounded,
          tone: colors.success,
        ),
      ),
    ]);
  }
}

class _ChartCard extends StatelessWidget {
  final String title;
  final Widget child;
  const _ChartCard({required this.title, required this.child});

  @override
  Widget build(BuildContext context) => AppCard(
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text(title, style: AppText.heading(context).copyWith(fontSize: 15)),
          const SizedBox(height: AppSpace.xs),
          child,
        ]),
      );
}

class _Nothing extends StatelessWidget {
  final String text;
  const _Nothing(this.text);

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: AppSpace.sm),
        child: Text(
          text,
          textAlign: TextAlign.center,
          style: AppText.body(context, color: CmmsColors.of(context).inkMuted),
        ),
      );
}

/// Departments by stopped hours. Tapping one filters the page.
class _DepartmentRanking extends StatelessWidget {
  final MachineReport report;
  final String? selected;
  final ValueChanged<String> onSelected;
  const _DepartmentRanking({required this.report, required this.selected, required this.onSelected});

  @override
  Widget build(BuildContext context) {
    final colors = CmmsColors.of(context);
    final isAr = context.isArabic;
    final ranked = [
      for (final code in report.departments) (code: code, hours: report.ofDepartment(code).split.stopped),
    ]..sort((a, b) => b.hours.compareTo(a.hours));
    final stopped = ranked.where((d) => d.hours >= 0.1).toList();
    final quiet = ranked.length - stopped.length;
    return _ChartCard(
      title: isAr ? 'ساعات الوقوف حسب القسم' : 'Stopped hours by department',
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        _RankedBars(
          suffix: isAr ? ' س' : ' h',
          selected: stopped.indexWhere((d) => d.code == selected),
          onTap: (i) => onSelected(stopped[i].code),
          items: [
            for (final d in stopped) (label: DepartmentCatalog.labelFor(d.code, isArabic: isAr), value: d.hours),
          ],
        ),
        if (quiet > 0)
          Text(
            isAr ? '$quiet أقسام من غير أي توقف متسجل' : '$quiet departments without a recorded stop',
            style: AppText.caption(context, color: colors.inkMuted),
          ),
      ]),
    );
  }
}

/// Label, bar and value per line, all bars on one scale.
class _RankedBars extends StatelessWidget {
  final List<({String label, double value})> items;
  final String suffix;
  final int selected;
  final ValueChanged<int>? onTap;
  const _RankedBars({required this.items, this.suffix = '', this.selected = -1, this.onTap});

  @override
  Widget build(BuildContext context) {
    final colors = CmmsColors.of(context);
    final longest = items.fold<double>(0, (m, i) => math.max(m, i.value));
    return Column(children: [
      for (var i = 0; i < items.length; i++)
        InkWell(
          onTap: onTap == null ? null : () => onTap!(i),
          borderRadius: AppRadius.smAll,
          child: Container(
            constraints: BoxConstraints(minHeight: onTap == null ? 30 : 40),
            color: i == selected ? colors.brand.withValues(alpha: 0.08) : null,
            child: Row(children: [
              Expanded(
                flex: 4,
                child: Text(items[i].label, maxLines: 1, overflow: TextOverflow.ellipsis, style: AppText.label(context)),
              ),
              const SizedBox(width: AppSpace.xs),
              Expanded(
                flex: 5,
                child: BlockBar(
                  share: longest <= 0 ? 0 : items[i].value / longest,
                  color: colors.brand,
                ),
              ),
              const SizedBox(width: AppSpace.xs),
              SizedBox(
                width: 62,
                child: Text(
                  '${context.reportNumber(items[i].value)}$suffix',
                  textAlign: TextAlign.end,
                  maxLines: 1,
                  style: AppText.label(context),
                ),
              ),
            ]),
          ),
        ),
    ]);
  }
}
