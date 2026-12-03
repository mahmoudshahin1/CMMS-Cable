import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../core/localization/app_strings.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/c_palette.dart';
import '../../../../core/widgets/c_kit.dart';
import '../../../auth/domain/enums/user_role.dart';
import '../../../auth/presentation/cubit/auth_cubit.dart';
import '../../domain/enums/work_order_status.dart';
import '../../domain/enums/work_order_type.dart';
import '../../domain/models/repair_step_model.dart';
import '../../domain/models/work_order_model.dart';
import '../cubit/work_order_cubit.dart';
import '../cubit/work_order_state.dart';
import '../widgets/interactive_work_order_action_card.dart';
import '../widgets/live_downtime_counter_widget.dart';
import '../widgets/live_mttr_timer_card.dart';
import '../widgets/parts_picker/spare_parts_picker_sheet.dart';
import '../widgets/repair/completion_sheet.dart';
import '../widgets/repair/failure_code_dropdown.dart';
import '../widgets/repair/pending_parts_sheet.dart';
import '../widgets/repair/repair_action_bar.dart';
import '../widgets/repair/repair_progress.dart';
import '../widgets/photos/photo_picker_row.dart';
import '../widgets/comments/wo_comments_section.dart';
import '../widgets/pm/pm_checklist_section.dart';
import '../widgets/wo_visuals.dart';
import '../widgets/work_order_activity_timeline_widget.dart';
import '../widgets/work_order_priority_header_card.dart';
import '../widgets/work_order_repair_form_section.dart';
import '../widgets/work_order_status_timeline_bar.dart';

/// Screen detailing a specific Work Order with redesigned collapsible sections
/// and a single sticky bottom action bar for active repairs.
class WorkOrderDetailScreen extends StatefulWidget {
  final WorkOrderModel workOrder;

  const WorkOrderDetailScreen({super.key, required this.workOrder});

  @override
  State<WorkOrderDetailScreen> createState() => _WorkOrderDetailScreenState();
}

class _WorkOrderDetailScreenState extends State<WorkOrderDetailScreen> {
  Timer? _timer;
  int _elapsedSeconds = 0;
  final TextEditingController _rootCauseController = TextEditingController();
  final TextEditingController _actionsTakenController = TextEditingController();
  List<RepairStepModel> _repairSteps = const [];
  String? _repairVoiceUrl;
  String? _failureCode;
  bool _showAuditLog = false;
  bool _isSubmitting = false;
  bool _pmChecklistComplete = false;

  @override
  void initState() {
    super.initState();
    _rootCauseController.text = widget.workOrder.rootCause ?? '';
    _actionsTakenController.text = widget.workOrder.actionsTaken ?? '';
    _rootCauseController.addListener(_onFormChanged);
    _actionsTakenController.addListener(_onFormChanged);
    _repairSteps = widget.workOrder.repairSteps;
    _repairVoiceUrl = widget.workOrder.repairVoiceUrl;
    _failureCode = widget.workOrder.failureCode;

    if (widget.workOrder.status == WorkOrderStatus.inProgress &&
        widget.workOrder.startedAt != null) {
      _elapsedSeconds = DateTime.now()
          .difference(widget.workOrder.startedAt!)
          .inSeconds;
      _startTimer();
    }
  }

  void _onFormChanged() {
    if (mounted) setState(() {});
  }

  void _startTimer() {
    _timer?.cancel();
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() => _elapsedSeconds++);
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    _rootCauseController.removeListener(_onFormChanged);
    _actionsTakenController.removeListener(_onFormChanged);
    _rootCauseController.dispose();
    _actionsTakenController.dispose();
    super.dispose();
  }

  String get _formattedTimer {
    final hours = _elapsedSeconds ~/ 3600;
    final minutes = (_elapsedSeconds % 3600) ~/ 60;
    final seconds = _elapsedSeconds % 60;
    return '${hours.toString().padLeft(2, '0')}:${minutes.toString().padLeft(2, '0')}:${seconds.toString().padLeft(2, '0')}';
  }

  Future<void> _openPartsPicker(WorkOrderModel wo) async {
    final picked = await showSparePartsPicker(
      context,
      machineId: wo.machineId,
    );
    if (!mounted || picked == null || picked.isEmpty) return;
    final currentUser = context.read<AuthCubit>().currentUser;
    await context.read<WorkOrderCubit>().addSpareParts(
      wo.id,
      picked,
      caller: currentUser,
    );
  }

  void _showMissingFieldsSheet(List<String> missingKeys) {
    showCSheet<void>(
      context: context,
      builder: (ctx) => Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const CIconTile(
                icon: Icons.checklist_rtl_rounded,
                color: CPalette.medium,
                size: 44,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  ctx.tr('repair_missing_title'),
                  style: TextStyle(
                    color: cTitleColor(ctx),
                    fontSize: 16.5,
                    fontWeight: FontWeight.w900,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          for (final key in missingKeys)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Row(
                children: [
                  const Icon(
                    Icons.circle,
                    size: 7,
                    color: CPalette.critical,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      ctx.tr(key),
                      style: TextStyle(
                        color: cTitleColor(ctx),
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          const SizedBox(height: 12),
          CGradientButton(
            label: ctx.tr('c_ok'),
            onPressed: () => Navigator.of(ctx).pop(),
          ),
        ],
      ),
    );
  }

  Future<void> _onPendingPartsOrResume(WorkOrderModel wo) async {
    final currentUser = context.read<AuthCubit>().currentUser;
    if (currentUser == null) return;
    if (wo.status == WorkOrderStatus.pendingParts) {
      setState(() => _isSubmitting = true);
      try {
        await context.read<WorkOrderCubit>().resumeWorkOrder(
          wo.id,
          caller: currentUser,
        );
      } finally {
        if (mounted) setState(() => _isSubmitting = false);
      }
      return;
    }
    final note = await showPendingPartsSheet(context);
    if (!mounted || note == null || note.isEmpty) return;
    setState(() => _isSubmitting = true);
    try {
      await context.read<WorkOrderCubit>().setPendingParts(
        wo.id,
        note: note,
        caller: currentUser,
      );
    } finally {
      if (mounted) setState(() => _isSubmitting = false);
    }
  }

  Future<void> _onFinishRepairPressed(
    WorkOrderModel wo,
    List<String> missingKeys,
  ) async {
    if (missingKeys.isNotEmpty) {
      _showMissingFieldsSheet(missingKeys);
      return;
    }

    final downtimeMinutes = DateTime.now()
        .difference(wo.createdAt)
        .inMinutes
        .clamp(0, 999999);

    final confirmed = await showCompletionSheet(
      context,
      workOrder: wo,
      rootCause: _rootCauseController.text.trim(),
      actionsTaken: _actionsTakenController.text.trim(),
      failureCode: _failureCode,
      initialDowntimeMinutes: downtimeMinutes,
    );
    if (!mounted || confirmed == null) return;

    setState(() => _isSubmitting = true);
    try {
      final currentUser = context.read<AuthCubit>().currentUser;
      await context.read<WorkOrderCubit>().completeWorkOrder(
        wo.id,
        rootCause: _rootCauseController.text.trim(),
        actionsTaken: _actionsTakenController.text.trim(),
        repairSteps: _repairSteps,
        repairVoiceUrl: _repairVoiceUrl,
        failureCode: _failureCode,
        downtimeMinutes: confirmed.downtimeMinutes,
        caller: currentUser,
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(context.tr('cwo_snack_repair_done')),
          behavior: SnackBarBehavior.floating,
          backgroundColor: AppColors.slateCard,
        ),
      );
    } finally {
      if (mounted) setState(() => _isSubmitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return BlocBuilder<WorkOrderCubit, WorkOrderState>(
      builder: (context, state) {
        WorkOrderModel wo = widget.workOrder;
        if (state is WorkOrderLoaded) {
          wo = state.allWorkOrders.firstWhere(
            (w) => w.id == widget.workOrder.id,
            orElse: () => widget.workOrder,
          );
        }

        final isCompleted =
            wo.status == WorkOrderStatus.completed ||
            wo.status == WorkOrderStatus.verified ||
            wo.status == WorkOrderStatus.verifiedClosed;
        final isTech = context.read<AuthCubit>().hasRole([
          UserRole.maintenanceTech,
        ]);
        final isTechActiveRepair =
            isTech &&
            (wo.status == WorkOrderStatus.inProgress ||
                wo.status == WorkOrderStatus.pendingParts);
        final isPreventive = wo.type == WorkOrderType.preventive;
        final progress = repairProgress(
          wo,
          isPreventive: isPreventive,
          rootCauseOverride: _rootCauseController.text,
          actionsTakenOverride: _actionsTakenController.text,
          failureCodeOverride: _failureCode ?? wo.failureCode,
          pmChecklistComplete:
              !isPreventive || wo.pmTemplateId == null || _pmChecklistComplete,
        );

        final machine = woFindMachine(context, wo.machineId);
        final partsCount = wo.spareParts.fold<int>(
          0,
          (sum, p) => sum + p.quantityUsed,
        );
        final tiles = <Widget>[
          if (!isCompleted)
            LiveDowntimeCounterWidget.fromWorkOrder(
              wo,
              style: LiveDowntimeStyle.tile,
            ),
          if (wo.status == WorkOrderStatus.inProgress)
            LiveMttrTimerCard(formattedTimer: _formattedTimer),
          WoMetricTile(
            label: context.tr('cwo_spare_parts_short'),
            value: '$partsCount',
            valueColor: cTitleColor(context),
          ),
        ];

        return Scaffold(
          bottomNavigationBar: isTechActiveRepair
              ? RepairActionBar(
                  readyToComplete: progress.missingKeys.isEmpty,
                  loading: _isSubmitting,
                  onCompletePressed: () =>
                      _onFinishRepairPressed(wo, progress.missingKeys),
                  onPendingPartsPressed: () => _onPendingPartsOrResume(wo),
                  secondaryLabel: wo.status == WorkOrderStatus.pendingParts
                      ? context.tr('pp_resume_btn')
                      : context.tr('repair_pending_parts_btn'),
                )
              : null,
          body: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                WorkOrderPriorityHeaderCard(workOrder: wo, machine: machine),
                WoOverlap(
                  overlap: 26,
                  child: SafeArea(
                    top: false,
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
                      child: _buildBody(
                        context,
                        wo,
                        isCompleted,
                        isTech,
                        isTechActiveRepair,
                        tiles,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildBody(
    BuildContext context,
    WorkOrderModel wo,
    bool isCompleted,
    bool isTech,
    bool isTechActiveRepair,
    List<Widget> tiles,
  ) {
    final rejectionNotes = wo.latestRejectionNotes;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        WorkOrderStatusTimelineBar(currentStatus: wo.status),
        const SizedBox(height: 12),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (var i = 0; i < tiles.length; i++) ...[
              if (i > 0) const SizedBox(width: 10),
              Expanded(child: tiles[i]),
            ],
          ],
        ),
        const SizedBox(height: 14),
        if (!isTechActiveRepair) ...[
          InteractiveWorkOrderActionCard(
            workOrder: wo,
            onRepairStarted: _startTimer,
          ),
          const SizedBox(height: 14),
        ] else if (rejectionNotes != null &&
            rejectionNotes.trim().isNotEmpty) ...[
          Container(
            margin: const EdgeInsets.only(bottom: 14),
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: AppColors.downMaintenanceRed.withValues(alpha: 0.10),
              borderRadius: BorderRadius.circular(16),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Icon(
                  Icons.warning_amber_rounded,
                  color: AppColors.downMaintenanceRed,
                  size: 22,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        context.tr('cwo_hs_rejected_title'),
                        style: const TextStyle(
                          color: AppColors.downMaintenanceRed,
                          fontSize: 12.5,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        rejectionNotes,
                        style: TextStyle(
                          color: cTitleColor(context),
                          fontSize: 12.5,
                          height: 1.35,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
        WorkOrderRepairFormSection(
          workOrder: wo,
          isCompleted: isCompleted,
          isTech: isTech,
          rootCauseController: _rootCauseController,
          actionsTakenController: _actionsTakenController,
          onOpenPartsPicker: () => _openPartsPicker(wo),
          repairSteps: _repairSteps,
          onStepsChanged: (steps) => setState(() => _repairSteps = steps),
          repairVoiceUrl: _repairVoiceUrl,
          onRepairVoiceUrlChanged: (url) =>
              setState(() => _repairVoiceUrl = url),
          diagnosisHeaderSlot: FailureCodeDropdown(
            selectedCode: _failureCode ?? wo.failureCode,
            enabled: isTechActiveRepair,
            onSelected: (fc) => setState(() => _failureCode = fc.code),
          ),
          checklistSlot: wo.pmTemplateId != null
              ? PmChecklistSection(
                  workOrderId: wo.id,
                  templateId: wo.pmTemplateId!,
                  enabled:
                      isTechActiveRepair &&
                      wo.status == WorkOrderStatus.inProgress,
                  onCompletionChanged: (complete) {
                    if (_pmChecklistComplete != complete) {
                      setState(() => _pmChecklistComplete = complete);
                    }
                  },
                )
              : null,
          photosSlot: WoPhotosSection(
            workOrderId: wo.id,
            canUpload: !isCompleted,
          ),
          commentsSlot: WoCommentsSection(workOrderId: wo.id),
        ),
        const SizedBox(height: 6),
        CSoftButton(
          key: const Key('cwo_toggle_audit_log_btn'),
          label: _showAuditLog
              ? context.tr('repair_hide_audit_log')
              : context.tr('repair_show_audit_log'),
          icon: _showAuditLog
              ? Icons.expand_less_rounded
              : Icons.history_rounded,
          onPressed: () => setState(() => _showAuditLog = !_showAuditLog),
        ),
        if (_showAuditLog) ...[
          const SizedBox(height: 12),
          WorkOrderActivityTimelineWidget(
            activityLogs: wo.activityLogs,
            workOrder: wo,
          ),
        ],
      ],
    );
  }
}
