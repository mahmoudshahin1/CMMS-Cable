import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../core/design/app_typography.dart';
import '../../../../core/design/cmms_colors.dart';
import '../../../../core/design/components/components.dart';
import '../../../../core/design/tokens.dart';
import '../../../../core/localization/app_strings.dart';
import '../../../../core/utils/bidi_text.dart';
import '../../../analytics/data/reliability_repository.dart';
import '../../../auth/presentation/cubit/auth_cubit.dart';
import '../../../auth/presentation/cubit/auth_state.dart';
import '../../../downtime/domain/models/downtime_log_model.dart';
import '../../../downtime/presentation/cubit/downtime_cubit.dart';
import '../../../downtime/presentation/cubit/downtime_state.dart';
import '../../../machine_reports/data/machine_report_repository.dart';
import '../../../machine_reports/presentation/screens/internal_stop_screen.dart';
import '../../../work_orders/data/failure_codes_repository.dart';
import '../../../work_orders/domain/enums/priority.dart';
import '../../../work_orders/domain/enums/work_order_status.dart';
import '../../../work_orders/domain/logic/order_rights.dart';
import '../../../work_orders/domain/models/work_order_model.dart';
import '../../../work_orders/presentation/cubit/work_order_cubit.dart';
import '../../../work_orders/presentation/cubit/work_order_state.dart';
import '../../../work_orders/presentation/screens/create_repair_request_screen.dart';
import '../../../work_orders/presentation/screens/work_order_detail_screen.dart';
import '../../../work_orders/presentation/widgets/wo_visuals.dart';
import '../../../work_orders/presentation/widgets/work_order_list_card.dart';
import '../../domain/enums/machine_status.dart';
import '../../domain/logic/breakdown_history.dart';
import '../../domain/models/machine_model.dart';
import '../cubit/machine_cubit.dart';
import '../cubit/machine_state.dart';
import '../widgets/machine_stops_tab.dart';
import '../widgets/scanner/scanned_machine_actions.dart';

/// Machine detail page opened from Plant Overview or by scanning a machine QR.
/// Uses [NestedScrollView] so the header, reliability chips, secondary actions,
/// and tabs scroll cleanly together. Report & secondary actions are strictly
/// permission-gated via [canReportMachineBreakdown].
class MachineDetailScreen extends StatefulWidget {
  final String machineCode;
  final MachineReliability? initialReliability;
  final MachineReportRepository reports;

  const MachineDetailScreen({
    super.key,
    required this.machineCode,
    this.initialReliability,
    this.reports = const MachineReportRepository(),
  });

  @override
  State<MachineDetailScreen> createState() => _MachineDetailScreenState();
}

class _MachineDetailScreenState extends State<MachineDetailScreen> {
  final ReliabilityRepository _reliabilityRepo = ReliabilityRepository();
  MachineReliability? _reliability;
  String? _loadedReliabilityMachineId;
  late DateTime _selectedMonth;
  MachinePeriodReport? _periodReport;
  bool _periodLoading = false;

  /// Raised when something may have been logged, so the list of stops is read again.
  int _stopsVersion = 0;

  @override
  void initState() {
    super.initState();
    _reliability = widget.initialReliability;
    final now = DateTime.now();
    _selectedMonth = DateTime(now.year, now.month);
  }

  Future<void> _ensureReliabilityLoaded(String machineId) async {
    if (widget.initialReliability == null) {
      final cached = await _reliabilityRepo.getCachedMachineReliability(machineId);
      if (mounted && cached != null) {
        setState(() => _reliability = cached);
      }
      final fresh = await _reliabilityRepo.fetchMachineReliability(machineId);
      if (mounted && fresh != null) {
        setState(() => _reliability = fresh);
      }
    }
    await _loadPeriodReport(machineId);
  }

  Future<void> _loadPeriodReport(String machineId) async {
    if (mounted) setState(() => _periodLoading = true);
    final from = DateTime(_selectedMonth.year, _selectedMonth.month, 1);
    final to = DateTime(_selectedMonth.year, _selectedMonth.month + 1, 1);
    final report = await _reliabilityRepo.fetchMachinePeriodReport(
      machineId,
      from: from,
      to: to,
    );
    if (mounted) {
      setState(() {
        _periodReport = report;
        _periodLoading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = CmmsColors.of(context);
    final machineState = context.watch<MachineCubit>().state;
    final woState = context.watch<WorkOrderCubit>().state;
    final dtState = context.watch<DowntimeCubit>().state;
    final authState = context.watch<AuthCubit>().state;
    final user = authState is Authenticated ? authState.user : null;

    final allMachines = machineState is MachineLoaded
        ? machineState.allMachines
        : const <MachineModel>[];
    final machine = allMachines
        .where(
          (m) =>
              m.code.toLowerCase() == widget.machineCode.toLowerCase() ||
              m.id.toLowerCase() == widget.machineCode.toLowerCase(),
        )
        .firstOrNull;

    if (machine == null) {
      return Scaffold(
        backgroundColor: colors.bg,
        body: Column(
          children: [
            ScreenHeader.compact(title: widget.machineCode),
            Expanded(
              child: EmptyView(
                icon: Icons.precision_manufacturing_outlined,
                title: context.tr('machine_detail_not_found'),
              ),
            ),
          ],
        ),
      );
    }

    final isDown =
        machine.status == MachineStatus.downtimeMaintenance ||
        machine.status == MachineStatus.downtimeProcess ||
        machine.status == MachineStatus.underRepair;

    final machineWos = woState is WorkOrderLoaded
        ? (woState.allWorkOrders
              .where(
                (w) =>
                    w.machineId == machine.id ||
                    w.machineId.toLowerCase() == machine.code.toLowerCase(),
              )
              .toList()
            ..sort((a, b) => b.createdAt.compareTo(a.createdAt)))
        : const <WorkOrderModel>[];

    final machineDowntime = dtState is DowntimeLoaded
        ? (dtState.allLogs
              .where(
                (d) =>
                    d.machineId == machine.id ||
                    d.machineId.toLowerCase() == machine.code.toLowerCase(),
              )
              .toList()
            ..sort((a, b) => b.startTime.compareTo(a.startTime)))
        : const <DowntimeLogModel>[];
    final recentDowntime = machineDowntime.take(20).toList();
    final history = buildBreakdownHistory(
      workOrders: machineWos,
      downtimeLogs: machineDowntime,
    ).take(30).toList();
    final activeDowntime = recentDowntime
        .where((d) => d.endTime == null)
        .firstOrNull;

    final canReport = canReportMachineBreakdown(user, machine);
    final canLogStop = canLogInternalStop(user, machine);
    final seesStops = seesInternalStops(user, machine);

    if (widget.initialReliability == null &&
        _loadedReliabilityMachineId != machine.id) {
      _loadedReliabilityMachineId = machine.id;
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => _ensureReliabilityLoaded(machine.id),
      );
    }

    final title = machine.name.isNotEmpty ? machine.name : machine.code;

    return Scaffold(
      backgroundColor: colors.bg,
      bottomNavigationBar: canReport || canLogStop
          ? StickyActionBar(
              primary: AppButton.primary(
                key: const Key('machine_detail_report_btn'),
                label: !canLogStop
                    ? context.tr('machine_detail_report_btn')
                    : canReport
                        ? (context.isArabic ? 'بلّغ عن عطل أو توقف' : 'Report a fault or a stop')
                        : (context.isArabic ? 'سجّل توقف داخلي' : 'Log an internal stop'),
                icon: canReport ? Icons.warning_amber_rounded : Icons.timer_outlined,
                large: true,
                expanded: true,
                fitLabel: true,
                onPressed: () async {
                  await Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (_) => canReport
                          ? CreateRepairRequestScreen(initialMachine: machine)
                          : InternalStopScreen(initialMachine: machine),
                    ),
                  );
                  if (mounted) setState(() => _stopsVersion++);
                },
              ),
            )
          : null,
      body: Column(
        children: [
          ScreenHeader.compact(
            title: title,
            subtitle:
                '${machine.factoryLabel(context.isArabic)} · ${machine.departmentLabel(context.isArabic)}',
          ),
          Expanded(
            child: DefaultTabController(
              length: seesStops ? 4 : 3,
              child: NestedScrollView(
              headerSliverBuilder: (context, innerBoxIsScrolled) => [
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(
                      AppSpace.md,
                      AppSpace.sm + 4,
                      AppSpace.md,
                      AppSpace.sm,
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Wrap(
                          spacing: AppSpace.sm,
                          runSpacing: AppSpace.xs,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: AppSpace.sm + 2,
                                vertical: 4,
                              ),
                              decoration: BoxDecoration(
                                color: colors.surfaceAlt,
                                borderRadius: AppRadius.smAll,
                                border: Border.all(color: colors.border),
                              ),
                              child: Text(
                                machine.code,
                                textDirection: TextDirection.ltr,
                                style: AppText.caption(context).copyWith(
                                  color: colors.ink,
                                  fontWeight: FontWeight.w800,
                                  fontFeatures: const [
                                    FontFeature.tabularFigures(),
                                  ],
                                ),
                              ),
                            ),
                            StatusChip.machine(
                              context,
                              machine.status,
                              compact: true,
                            ),
                            if (isDown && activeDowntime != null)
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: AppSpace.sm,
                                  vertical: 4,
                                ),
                                decoration: BoxDecoration(
                                  color: colors.danger.withValues(alpha: 0.12),
                                  borderRadius: AppRadius.pillAll,
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(
                                      Icons.timer_outlined,
                                      size: 13,
                                      color: colors.danger,
                                    ),
                                    const SizedBox(width: 4),
                                    Text(
                                      _formatDuration(
                                        context,
                                        DateTime.now().difference(
                                          activeDowntime.startTime,
                                        ),
                                      ),
                                      style: AppText.caption(context).copyWith(
                                        color: colors.danger,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                          ],
                        ),
                        const SizedBox(height: AppSpace.sm + 4),
                  IntrinsicHeight(
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Expanded(
                          child: StatTile(
                            value: formatMobileMtbf(
                              _reliability?.mtbfHours,
                              isArabic: context.isArabic,
                            ),
                            label: context.isArabic
                                ? 'تشغيل بين كل عطلين (90 يوم)'
                                : 'Run between breakdowns (90 days)',
                            subtitle: _reliability?.mtbfHours == null
                                ? (context.isArabic
                                      ? 'لا توجد بيانات كافية'
                                      : 'Not enough data')
                                : null,
                            icon: Icons.timeline_rounded,
                            tone: colors.brand,
                          ),
                        ),
                        const SizedBox(width: AppSpace.sm + 2),
                        Expanded(
                          child: StatTile(
                            value: formatMobileMttr(
                              _reliability?.mttrMinutes,
                              isArabic: context.isArabic,
                            ),
                            label: context.isArabic
                                ? 'متوسط الإصلاح (90 يوم)'
                                : 'Average repair (90 days)',
                            subtitle: _reliability?.mttrMinutes == null
                                ? (context.isArabic
                                      ? 'لا توجد بيانات كافية'
                                      : 'Not enough data')
                                : null,
                            icon: Icons.build_circle_outlined,
                            tone: colors.info,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
          SliverPersistentHeader(
            pinned: true,
            delegate: _TabBarHeaderDelegate(
              color: colors.surface,
              borderColor: colors.border,
              tabBar: TabBar(
                isScrollable: seesStops,
                tabAlignment: seesStops ? TabAlignment.start : null,
                labelColor: colors.brand,
                unselectedLabelColor: colors.inkMuted,
                indicatorColor: colors.brand,
                dividerColor: Colors.transparent,
                tabs: [
                  Tab(
                    text:
                        '${context.tr('machine_detail_tab_downtime')} (${history.length})',
                  ),
                  Tab(
                    text:
                        '${context.tr('machine_detail_tab_wos')} (${machineWos.length})',
                  ),
                  if (seesStops)
                    Tab(
                      key: const Key('machine_detail_stops_tab'),
                      text: context.isArabic ? 'توقفات داخلية' : 'Internal stops',
                    ),
                  Tab(
                    text: context.isArabic ? 'التقرير الشهري' : 'Monthly',
                  ),
                ],
              ),
            ),
          ),
        ],
        body: TabBarView(
          children: [
            _buildHistoryTab(context, history),
            _buildWorkOrdersTab(context, machineWos, machine),
            if (seesStops)
              MachineStopsTab(
                machineId: machine.id,
                month: _selectedMonth,
                version: _stopsVersion,
                repository: widget.reports,
                header: _monthSwitcher(context, machine),
              ),
            _buildPeriodReportTab(context, machine),
          ],
        ),
            ),
            ),
          ),
        ],
      ),
    );
  }

  String? _failureName(BuildContext context, String? code) {
    if (code == null) return null;
    for (final f in FailureCodesRepository.defaults) {
      if (f.code == code) return context.isArabic ? f.nameAr : f.nameEn;
    }
    return null;
  }

  Widget _buildHistoryTab(
    BuildContext context,
    List<BreakdownHistoryEntry> rows,
  ) {
    if (rows.isEmpty) {
      return ListView(
        padding: const EdgeInsets.symmetric(vertical: AppSpace.md),
        children: [
          EmptyView(
            icon: Icons.history_rounded,
            title: context.tr('machine_detail_no_downtime'),
          ),
        ],
      );
    }
    return SingleChildScrollView(
      key: const Key('machine_breakdown_history_list'),
      padding: const EdgeInsets.fromLTRB(
        AppSpace.md,
        AppSpace.sm + 4,
        AppSpace.md,
        AppSpace.xl,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (var i = 0; i < rows.length; i++) ...[
            if (i > 0) const SizedBox(height: AppSpace.sm + 2),
            _buildHistoryRow(context, rows[i]),
          ],
        ],
      ),
    );
  }

  Widget _buildHistoryRow(BuildContext ctx, BreakdownHistoryEntry row) {
    final colors = CmmsColors.of(ctx);
    final wo = row.workOrder;
    final title = wo != null
        ? wo.title
        : (row.downtimeLog!.reason.isNotEmpty
              ? row.downtimeLog!.reason
              : ctx.tr('machine_history_standalone_stop'));
    final failureName = _failureName(ctx, row.failureCode);
    return AppCard(
      key: Key('machine_history_row_${row.id}'),
      padding: const EdgeInsets.all(AppSpace.sm + 6),
      onTap: wo == null
          ? null
          : () => Navigator.of(ctx).push(
              MaterialPageRoute(
                builder: (_) => WorkOrderDetailScreen(workOrder: wo),
              ),
            ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  textDirection: textDirectionFor(title),
                  style: AppText.label(ctx).copyWith(
                    color: colors.ink,
                    fontSize: 14,
                  ),
                ),
              ),
              const SizedBox(width: AppSpace.sm),
              if (wo != null)
                StatusChip.workOrder(ctx, wo.status, compact: true)
              else
                StatusChip(
                  label: ctx.tr('machine_history_standalone_stop'),
                  bg: (row.downtimeLog!.endTime == null
                          ? colors.danger
                          : colors.brand)
                      .withValues(alpha: 0.14),
                  fg: row.downtimeLog!.endTime == null
                      ? colors.danger
                      : colors.brand,
                  icon: Icons.pause_circle_outline_rounded,
                  compact: true,
                ),
            ],
          ),
          if (row.failureCode != null) ...[
            const SizedBox(height: AppSpace.xs + 2),
            Wrap(
              spacing: AppSpace.xs + 2,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                if (failureName != null)
                  Text(
                    failureName,
                    style: AppText.caption(ctx).copyWith(
                      color: colors.ink,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                Text(
                  row.failureCode!,
                  textDirection: TextDirection.ltr,
                  style: AppText.caption(ctx).copyWith(
                    color: colors.inkMuted,
                  ),
                ),
              ],
            ),
          ],
          const SizedBox(height: AppSpace.xs + 2),
          Row(
            children: [
              Text(
                _formatDate(row.at),
                textDirection: TextDirection.ltr,
                style: AppText.caption(ctx).copyWith(
                  color: colors.inkMuted,
                ),
              ),
              const Spacer(),
              if (row.downtimeMinutes != null)
                Text(
                  ctx.trArgs('machine_history_downtime_min', {
                    'n': '${row.downtimeMinutes}',
                  }),
                  style: AppText.caption(ctx).copyWith(
                    color: colors.danger,
                    fontWeight: FontWeight.w700,
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildWorkOrdersTab(
    BuildContext context,
    List<WorkOrderModel> orders,
    MachineModel machine,
  ) {
    if (orders.isEmpty) {
      return ListView(
        padding: const EdgeInsets.symmetric(vertical: AppSpace.md),
        children: [
          EmptyView(
            icon: Icons.assignment_outlined,
            title: context.tr('machine_detail_no_wos'),
          ),
        ],
      );
    }
    return ListView.builder(
      padding: const EdgeInsets.fromLTRB(
        AppSpace.md,
        AppSpace.sm + 4,
        AppSpace.md,
        AppSpace.xl,
      ),
      itemCount: orders.length,
      itemBuilder: (ctx, i) =>
          WorkOrderListCard(workOrder: orders[i], machine: machine),
    );
  }

  /// The month of the internal stops and of the monthly report.
  Widget _monthSwitcher(BuildContext context, MachineModel machine) {
    final month = '${_selectedMonth.year}-${_selectedMonth.month.toString().padLeft(2, '0')}';
    void go(int by) {
      setState(() => _selectedMonth = DateTime(_selectedMonth.year, _selectedMonth.month + by));
      _loadPeriodReport(machine.id);
    }

    return AppCard(
      padding: const EdgeInsets.all(AppSpace.sm),
      child: Row(
        children: [
          IconButton(icon: const Icon(Icons.chevron_left_rounded), onPressed: () => go(-1)),
          Expanded(
            child: Text(
              context.isArabic ? 'الفترة: $month' : 'Period: $month',
              textAlign: TextAlign.center,
              style: AppText.title(context).copyWith(fontSize: 15),
            ),
          ),
          IconButton(icon: const Icon(Icons.chevron_right_rounded), onPressed: () => go(1)),
        ],
      ),
    );
  }

  Widget _buildPeriodReportTab(BuildContext context, MachineModel machine) {
    final colors = CmmsColors.of(context);
    final isAr = context.isArabic;
    final report = _periodReport;
    return ListView(
      padding: const EdgeInsets.fromLTRB(
        AppSpace.md,
        AppSpace.sm + 4,
        AppSpace.md,
        AppSpace.xl,
      ),
      children: [
        _monthSwitcher(context, machine),
        const SizedBox(height: AppSpace.sm),
        if (_periodLoading)
          const Padding(
            padding: EdgeInsets.all(AppSpace.lg),
            child: Center(child: CircularProgressIndicator()),
          )
        else if (report == null)
          EmptyView(
            icon: Icons.bar_chart_rounded,
            title: isAr
                ? 'لا تتوفر بيانات للفترة المحددة'
                : 'No period report available',
          )
        else ...[
          Row(
            children: [
              Expanded(
                child: _periodKpiTile(
                  context,
                  label: isAr ? 'بين كل عطلين' : 'Between breakdowns',
                  value: report.mtbfHours != null
                      ? '${report.mtbfHours!.toStringAsFixed(1)} ${isAr ? 'س' : 'h'}'
                      : '—',
                ),
              ),
              const SizedBox(width: AppSpace.sm),
              Expanded(
                child: _periodKpiTile(
                  context,
                  label: isAr ? 'متوسط الإصلاح' : 'Average repair',
                  value: report.mttrMinutes != null
                      ? '${report.mttrMinutes!.toStringAsFixed(0)} ${isAr ? 'د' : 'min'}'
                      : '—',
                ),
              ),
              const SizedBox(width: AppSpace.sm),
              Expanded(
                child: _periodKpiTile(
                  context,
                  label: isAr ? 'الأعطال' : 'Breakdowns',
                  value: '${report.breakdownCount}',
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpace.md),
          if (report.workOrders.isEmpty)
            EmptyView(
              icon: Icons.assignment_turned_in_outlined,
              title: isAr ? 'لا توجد بلاغات في هذا الشهر' : 'No work orders this month',
            )
          else
            for (final wo in report.workOrders)
              Padding(
                padding: const EdgeInsets.only(bottom: AppSpace.sm),
                child: AppCard(
                  padding: EdgeInsets.zero,
                  child: ExpansionTile(
                    title: Text(
                      wo.title,
                      style: AppText.body(context).copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    subtitle: Text(
                      '${_statusText(context, wo.status)} • ${_priorityText(context, wo.priority)}'
                      '${wo.closedAt != null ? ' • ${_formatDate(wo.closedAt!)}' : ''}',
                      style: AppText.caption(context).copyWith(
                        color: colors.inkMuted,
                      ),
                    ),
                    childrenPadding: const EdgeInsets.fromLTRB(
                      AppSpace.md,
                      0,
                      AppSpace.md,
                      AppSpace.md,
                    ),
                    children: [
                      if (wo.rootCause != null && wo.rootCause!.isNotEmpty)
                        Align(
                          alignment: AlignmentDirectional.centerStart,
                          child: Text(
                            '${isAr ? 'السبب الجذري' : 'Root cause'}: ${wo.rootCause}',
                            style: AppText.body(context),
                          ),
                        ),
                      if (wo.actionsTaken != null && wo.actionsTaken!.isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.only(top: AppSpace.xs),
                          child: Align(
                            alignment: AlignmentDirectional.centerStart,
                            child: Text(
                              '${isAr ? 'الإجراءات' : 'Actions'}: ${wo.actionsTaken}',
                              style: AppText.body(context),
                            ),
                          ),
                        ),
                      if (wo.downtimeMinutes != null)
                        Padding(
                          padding: const EdgeInsets.only(top: AppSpace.xs),
                          child: Align(
                            alignment: AlignmentDirectional.centerStart,
                            child: Text(
                              '${isAr ? 'التوقف' : 'Downtime'}: ${wo.downtimeMinutes} ${isAr ? 'دقيقة' : 'min'}',
                              style: AppText.caption(context).copyWith(
                                color: colors.inkMuted,
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
        ],
      ],
    );
  }

  /// The report sends codes; people read words.
  String _statusText(BuildContext context, String code) {
    final status = WorkOrderStatus.values.where((s) => s.name == code).firstOrNull;
    return status == null ? code : woStatusLabel(context, status);
  }

  String _priorityText(BuildContext context, String code) {
    final priority = Priority.values.where((p) => p.name == code.toLowerCase()).firstOrNull;
    return priority == null ? code : woPriorityLabel(context, priority);
  }

  Widget _periodKpiTile(
    BuildContext context, {
    required String label,
    required String value,
  }) {
    final colors = CmmsColors.of(context);
    return AppCard(
      padding: const EdgeInsets.all(AppSpace.sm),
      child: Column(
        children: [
          Text(
            value,
            textDirection: TextDirection.ltr,
            style: AppText.title(context).copyWith(
              fontWeight: FontWeight.w800,
              color: colors.brand,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            label,
            style: AppText.caption(context).copyWith(color: colors.inkMuted),
          ),
        ],
      ),
    );
  }

  String _formatDuration(BuildContext context, Duration d) {
    final mins = d.inMinutes.clamp(0, 999999);
    if (mins < 60) {
      return context.isArabic ? '$mins د' : '${mins}m';
    }
    final h = mins ~/ 60;
    final m = mins % 60;
    return context.isArabic ? '$h س $m د' : '${h}h ${m}m';
  }

  String _formatDate(DateTime dt) {
    final local = dt.toLocal();
    return '${local.year}-${local.month.toString().padLeft(2, '0')}-${local.day.toString().padLeft(2, '0')} '
        '${local.hour.toString().padLeft(2, '0')}:${local.minute.toString().padLeft(2, '0')}';
  }
}

class _TabBarHeaderDelegate extends SliverPersistentHeaderDelegate {
  final TabBar tabBar;
  final Color color;
  final Color borderColor;

  _TabBarHeaderDelegate({
    required this.tabBar,
    required this.color,
    required this.borderColor,
  });

  @override
  double get minExtent => tabBar.preferredSize.height + 1;

  @override
  double get maxExtent => tabBar.preferredSize.height + 1;

  @override
  Widget build(
    BuildContext context,
    double shrinkOffset,
    bool overlapsContent,
  ) {
    return Container(
      decoration: BoxDecoration(
        color: color,
        border: Border(bottom: BorderSide(color: borderColor)),
      ),
      child: tabBar,
    );
  }

  @override
  bool shouldRebuild(covariant _TabBarHeaderDelegate oldDelegate) =>
      oldDelegate.tabBar != tabBar ||
      oldDelegate.color != color ||
      oldDelegate.borderColor != borderColor;
}
