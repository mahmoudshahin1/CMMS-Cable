import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../core/localization/app_strings.dart';
import '../../../../core/theme/c_palette.dart';
import '../../../../core/utils/bidi_text.dart';
import '../../../../core/widgets/c_kit.dart';
import '../../../analytics/data/reliability_repository.dart';
import '../../../auth/presentation/cubit/auth_cubit.dart';
import '../../../auth/presentation/cubit/auth_state.dart';
import '../../../downtime/domain/models/downtime_log_model.dart';
import '../../../downtime/presentation/cubit/downtime_cubit.dart';
import '../../../downtime/presentation/cubit/downtime_state.dart';
import '../../../work_orders/domain/models/work_order_model.dart';
import '../../../work_orders/presentation/cubit/work_order_cubit.dart';
import '../../../work_orders/presentation/cubit/work_order_state.dart';
import '../../../work_orders/presentation/screens/create_repair_request_screen.dart';
import '../../../work_orders/presentation/widgets/work_order_list_card.dart';
import '../../../work_orders/presentation/widgets/wo_visuals.dart';
import '../../domain/enums/department_type.dart';
import '../../domain/logic/breakdown_history.dart';
import '../../../work_orders/data/failure_codes_repository.dart';
import '../../../work_orders/presentation/screens/work_order_detail_screen.dart';
import '../../domain/enums/machine_status.dart';
import '../../domain/models/machine_model.dart';
import '../cubit/machine_cubit.dart';
import '../cubit/machine_state.dart';
import '../widgets/downtime_report_sheet.dart';
import '../widgets/production_update_sheet.dart';

/// Machine detail page opened from Plant Overview or by scanning a machine QR.
/// Works fully offline from cached [MachineCubit], [WorkOrderCubit], and
/// [DowntimeCubit] state.
class MachineDetailScreen extends StatefulWidget {
  final String machineCode;
  final MachineReliability? initialReliability;

  const MachineDetailScreen({
    super.key,
    required this.machineCode,
    this.initialReliability,
  });

  @override
  State<MachineDetailScreen> createState() => _MachineDetailScreenState();
}

class _MachineDetailScreenState extends State<MachineDetailScreen>
    with SingleTickerProviderStateMixin {
  late final TabController _tabController;
  final ReliabilityRepository _reliabilityRepo = ReliabilityRepository();
  MachineReliability? _reliability;
  String? _loadedReliabilityMachineId;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 2, vsync: this);
    _reliability = widget.initialReliability;
  }

  Future<void> _ensureReliabilityLoaded(String machineId) async {
    if (widget.initialReliability != null) return;
    final cached = await _reliabilityRepo.getCachedMachineReliability(machineId);
    if (mounted && cached != null) {
      setState(() => _reliability = cached);
    }
    final fresh = await _reliabilityRepo.fetchMachineReliability(machineId);
    if (mounted && fresh != null) {
      setState(() => _reliability = fresh);
    }
  }

  @override
  void dispose() {
    _tabController.dispose();
    super.dispose();
  }

  Color _statusColor(MachineStatus status) {
    switch (status) {
      case MachineStatus.running:
        return CPalette.done;
      case MachineStatus.underRepair:
      case MachineStatus.preventiveMaintenance:
        return CPalette.fixing;
      case MachineStatus.downtimeMaintenance:
      case MachineStatus.downtimeProcess:
        return CPalette.critical;
      case MachineStatus.idle:
      case MachineStatus.offline:
        return CPalette.medium;
    }
  }

  String _statusLabel(BuildContext context, MachineStatus status) {
    final isAr = context.isArabic;
    switch (status) {
      case MachineStatus.running:
        return isAr ? 'تعمل' : 'Running';
      case MachineStatus.underRepair:
        return isAr ? 'قيد الصيانة' : 'Under Repair';
      case MachineStatus.preventiveMaintenance:
        return isAr ? 'صيانة وقائية' : 'Preventive Maintenance';
      case MachineStatus.downtimeMaintenance:
        return isAr ? 'توقف صيانة' : 'Maintenance Stop';
      case MachineStatus.downtimeProcess:
        return isAr ? 'توقف تشغيل' : 'Process Stop';
      case MachineStatus.idle:
        return isAr ? 'متوقفة / خاملة' : 'Idle';
      case MachineStatus.offline:
        return isAr ? 'غير متصلة' : 'Offline';
    }
  }

  @override
  Widget build(BuildContext context) {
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
        appBar: AppBar(title: Text(widget.machineCode)),
        body: Center(
          child: Text(
            context.tr('machine_detail_not_found'),
            style: TextStyle(color: cMutedColor(context), fontSize: 15),
          ),
        ),
      );
    }

    final isDown =
        machine.status == MachineStatus.downtimeMaintenance ||
        machine.status == MachineStatus.downtimeProcess ||
        machine.status == MachineStatus.underRepair;
    final statusColor = _statusColor(machine.status);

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
    // "تاريخ الأعطال": breakdown/corrective WOs + standalone downtime logs.
    final history = buildBreakdownHistory(
      workOrders: machineWos,
      downtimeLogs: machineDowntime,
    ).take(30).toList();
    final activeDowntime = recentDowntime
        .where((d) => d.endTime == null)
        .firstOrNull;

    final canProduce = user != null && canRecordProduction(context, machine);
    if (widget.initialReliability == null &&
        _loadedReliabilityMachineId != machine.id) {
      _loadedReliabilityMachineId = machine.id;
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => _ensureReliabilityLoaded(machine.id),
      );
    }

    return Scaffold(
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          WoHeader(
            title: machine.name.isNotEmpty ? machine.name : machine.code,
            bottomPadding: 20,
            bottom: Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Wrap(
                spacing: 8,
                runSpacing: 6,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.16),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Text(
                      machine.code,
                      textDirection: TextDirection.ltr,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 13,
                        fontWeight: FontWeight.w900,
                        fontFamily: 'monospace',
                      ),
                    ),
                  ),
                  Text(
                    machine.department.localizedName(context.isArabic),
                    style: TextStyle(
                      color: Colors.white.withValues(alpha: 0.85),
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: statusColor,
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Text(
                      _statusLabel(context, machine.status),
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 12,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                  if (isDown && activeDowntime != null)
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: CPalette.critical.withValues(alpha: 0.25),
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Text(
                        _formatDuration(
                          context,
                          DateTime.now().difference(activeDowntime.startTime),
                        ),
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 11.5,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                CGradientButton(
                  key: const Key('machine_detail_report_btn'),
                  label: context.tr('machine_detail_report_btn'),
                  icon: Icons.warning_amber_rounded,
                  solidColor: CPalette.critical,
                  onPressed: () {
                    Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (_) =>
                            CreateRepairRequestScreen(initialMachine: machine),
                      ),
                    );
                  },
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: CStatTile(
                        value: formatMobileMtbf(
                          _reliability?.mtbfHours,
                          isArabic: context.isArabic,
                        ),
                        label: 'MTBF (90d)',
                        valueColor: CPalette.blue,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: CStatTile(
                        value: formatMobileMttr(
                          _reliability?.mttrMinutes,
                          isArabic: context.isArabic,
                        ),
                        label: 'MTTR (90d)',
                        valueColor: CPalette.fixing,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: CSoftButton(
                        label: context.tr('sm_log_downtime'),
                        icon: Icons.timer_outlined,
                        height: 42,
                        onPressed: () =>
                            DowntimeReportSheet.show(context, machine),
                      ),
                    ),
                    if (canProduce) ...[
                      const SizedBox(width: 8),
                      Expanded(
                        child: CSoftButton(
                          label: context.tr('sm_update_production'),
                          icon: Icons.speed_rounded,
                          height: 42,
                          onPressed: () =>
                              ProductionUpdateSheet.show(context, machine),
                        ),
                      ),
                    ],
                  ],
                ),
              ],
            ),
          ),
          TabBar(
            controller: _tabController,
            labelColor: CPalette.sky,
            unselectedLabelColor: cMutedColor(context),
            indicatorColor: CPalette.sky,
            tabs: [
              Tab(
                text:
                    '${context.tr('machine_detail_tab_downtime')} (${history.length})',
              ),
              Tab(
                text:
                    '${context.tr('machine_detail_tab_wos')} (${machineWos.length})',
              ),
            ],
          ),
          Expanded(
            child: TabBarView(
              controller: _tabController,
              children: [
                _buildHistoryTab(context, history),
                _buildWorkOrdersTab(context, machineWos, machine),
              ],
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
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text(
            context.tr('machine_detail_no_downtime'),
            textAlign: TextAlign.center,
            style: TextStyle(color: cMutedColor(context), fontSize: 13.5),
          ),
        ),
      );
    }
    return ListView.separated(
      key: const Key('machine_breakdown_history_list'),
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
      itemCount: rows.length,
      separatorBuilder: (_, __) => const SizedBox(height: 10),
      itemBuilder: (ctx, i) {
        final row = rows[i];
        final wo = row.workOrder;
        final title = wo != null
            ? wo.title
            : (row.downtimeLog!.reason.isNotEmpty
                  ? row.downtimeLog!.reason
                  : ctx.tr('machine_history_standalone_stop'));
        final failureName = _failureName(ctx, row.failureCode);
        return CCard(
          key: Key('machine_history_row_${row.id}'),
          padding: const EdgeInsets.all(14),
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
                      textDirection: textDirectionFor(title),
                      style: TextStyle(
                        color: cTitleColor(ctx),
                        fontSize: 14,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  if (wo != null)
                    CStatusPill(
                      label: woStatusLabel(ctx, wo.status),
                      color: woStatusColor(wo.status),
                    )
                  else
                    CStatusPill(
                      label: ctx.tr('machine_history_standalone_stop'),
                      color: row.downtimeLog!.endTime == null
                          ? CPalette.critical
                          : CPalette.blue,
                    ),
                ],
              ),
              if (row.failureCode != null) ...[
                const SizedBox(height: 6),
                Row(
                  children: [
                    if (failureName != null)
                      Flexible(
                        child: Text(
                          failureName,
                          style: TextStyle(
                            color: cTitleColor(ctx),
                            fontSize: 12.5,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    const SizedBox(width: 6),
                    Text(
                      row.failureCode!,
                      textDirection: TextDirection.ltr,
                      style: TextStyle(color: cMutedColor(ctx), fontSize: 12),
                    ),
                  ],
                ),
              ],
              const SizedBox(height: 6),
              Row(
                children: [
                  Text(
                    _formatDate(row.at),
                    textDirection: TextDirection.ltr,
                    style: TextStyle(color: cMutedColor(ctx), fontSize: 12),
                  ),
                  const Spacer(),
                  if (row.downtimeMinutes != null)
                    Text(
                      ctx.trArgs('machine_history_downtime_min', {
                        'n': '${row.downtimeMinutes}',
                      }),
                      style: TextStyle(
                        color: CPalette.critical,
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                ],
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildWorkOrdersTab(
    BuildContext context,
    List<WorkOrderModel> orders,
    MachineModel machine,
  ) {
    if (orders.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text(
            context.tr('machine_detail_no_wos'),
            textAlign: TextAlign.center,
            style: TextStyle(color: cMutedColor(context), fontSize: 13.5),
          ),
        ),
      );
    }
    return ListView.builder(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
      itemCount: orders.length,
      itemBuilder: (ctx, i) =>
          WorkOrderListCard(workOrder: orders[i], machine: machine),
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
