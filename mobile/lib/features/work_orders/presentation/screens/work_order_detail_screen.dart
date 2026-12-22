import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../core/auth/user_directory_helper.dart';
import '../../../../core/design/app_typography.dart';
import '../../../../core/design/cmms_colors.dart';
import '../../../../core/design/components/components.dart';
import '../../../../core/design/tokens.dart';
import '../../../../core/localization/app_strings.dart';
import '../../../assets/domain/models/machine_model.dart';
import '../../../auth/domain/enums/user_role.dart';
import '../../../auth/domain/models/user_model.dart';
import '../../../auth/presentation/cubit/auth_cubit.dart';
import '../../data/failure_codes_repository.dart';
import '../../domain/enums/work_order_status.dart';
import '../../domain/enums/work_order_type.dart';
import '../../domain/logic/work_order_security_guard.dart';
import '../../domain/models/repair_step_model.dart';
import '../../domain/models/work_order_model.dart';
import '../cubit/work_order_cubit.dart';
import '../cubit/work_order_state.dart';
import '../widgets/assign_technician_dialog.dart';
import '../widgets/specialty_tracks_card.dart';
import '../widgets/failure_category_selector.dart';
import '../widgets/comments/wo_comments_section.dart';
import '../widgets/handshake/action_card_supervisor_review_section.dart';
import '../widgets/handshake/handshake_action_controller.dart';
import '../widgets/interactive_work_order_action_card.dart';
import '../widgets/live_downtime_counter_widget.dart';
import '../widgets/parts_picker/spare_parts_picker_sheet.dart';
import '../widgets/photos/photo_picker_row.dart';
import '../widgets/pm/pm_checklist_section.dart';
import '../widgets/repair/completion_sheet.dart';
import '../widgets/repair/failure_code_dropdown.dart';
import '../widgets/repair/pending_parts_sheet.dart';
import '../widgets/repair/repair_action_bar.dart';
import '../widgets/repair/repair_progress.dart';
import '../widgets/wo_visuals.dart';
import '../widgets/work_order_activity_timeline_widget.dart';
import '../widgets/work_order_priority_header_card.dart';
import '../widgets/work_order_repair_form_section.dart';
import '../widgets/work_order_status_timeline_bar.dart';

/// Work Order detail screen:
/// - Compact summary header (WO#, machine, status, priority, small timer chips)
/// - Single "Current step" panel with role-contextual info/action
/// - Numbered accordion sections (without card-in-card nesting)
/// - History collapsed at the bottom
/// - Single [StickyActionBar] for the current role + state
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
  final TextEditingController _testRunNotesController = TextEditingController();
  String _testRunOutcome = 'fixed';
  bool _showTestRunValidationError = false;
  List<RepairStepModel> _repairSteps = const [];
  String? _repairVoiceUrl;
  String? _failureCode;
  List<String> _repairCategories = const [];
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
    _repairCategories = List<String>.from(widget.workOrder.failureCategories);

    if (widget.workOrder.status == WorkOrderStatus.inProgress &&
        widget.workOrder.startedAt != null) {
      _elapsedSeconds = DateTime.now()
          .difference(widget.workOrder.startedAt!)
          .inSeconds;
      _startTimer();
    }

    // Automatically stamp maintenance receipt the first time a maintenance
    // supervisor or maintenance engineer opens this fault report.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final currentUser = context.read<AuthCubit>().currentUser;
      if (currentUser != null &&
          currentUser.role.isMaintenanceLead &&
          widget.workOrder.acknowledgedAt == null) {
        context.read<WorkOrderCubit>().acknowledgeWorkOrder(
          widget.workOrder.id,
          caller: currentUser,
        );
      }
    });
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
    _testRunNotesController.dispose();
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
    showAppSheet<void>(
      context,
      title: context.tr('repair_missing_title'),
      body: (ctx) {
        final colors = CmmsColors.of(ctx);
        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final key in missingKeys)
              Padding(
                padding: const EdgeInsets.only(bottom: AppSpace.sm),
                child: Row(
                  children: [
                    Icon(Icons.circle, size: 7, color: colors.danger),
                    const SizedBox(width: AppSpace.sm + 2),
                    Expanded(
                      child: Text(
                        ctx.tr(key),
                        style: AppText.body(ctx).copyWith(
                          color: colors.ink,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
          ],
        );
      },
      actions: [
        AppButton.primary(
          label: context.tr('c_ok'),
          expanded: true,
          onPressed: () => Navigator.of(context).pop(),
        ),
      ],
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
        SnackBar(content: Text(context.tr('cwo_snack_repair_done'))),
      );
    } finally {
      if (mounted) setState(() => _isSubmitting = false);
    }
  }

  Future<void> _onSupervisorApprove(WorkOrderModel wo, UserModel user) async {
    setState(() => _isSubmitting = true);
    try {
      await HandshakeActionController(
        context: context,
        workOrder: wo,
      ).approveAndClose(user);
    } finally {
      if (mounted) setState(() => _isSubmitting = false);
    }
  }

  Future<void> _onSupervisorReject(WorkOrderModel wo, UserModel user) async {
    final reason = await showSupervisorRejectSheet(context);
    if (!mounted || reason == null || reason.isEmpty) return;
    setState(() => _isSubmitting = true);
    try {
      await HandshakeActionController(
        context: context,
        workOrder: wo,
      ).rejectCompletion(user, reason);
    } finally {
      if (mounted) setState(() => _isSubmitting = false);
    }
  }

  Future<String?> _showReopenSheet(BuildContext context) async {
    final controller = TextEditingController();
    final isAr = context.isArabic;
    final reason = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      builder: (sheetCtx) => StatefulBuilder(
        builder: (ctx, setModalState) {
          final valid = controller.text.trim().isNotEmpty;
          return AppSheet(
            title: isAr ? 'إعادة فتح البلاغ' : 'Reopen Work Order',
            body: TextField(
              key: const Key('reopen_reason_field'),
              controller: controller,
              maxLines: 3,
              onChanged: (_) => setModalState(() {}),
              decoration: InputDecoration(
                hintText: isAr
                    ? 'اكتب سبب إعادة فتح البلاغ...'
                    : 'Reason for reopening...',
              ),
            ),
            actions: [
              AppButton.outline(
                label: ctx.tr('c_cancel'),
                onPressed: () => Navigator.of(ctx).pop(),
              ),
              AppButton.primary(
                key: const Key('reopen_confirm_btn'),
                label: isAr ? 'تأكيد إعادة الفتح' : 'Confirm Reopen',
                icon: Icons.replay_rounded,
                onPressed: valid
                    ? () => Navigator.of(ctx).pop(controller.text.trim())
                    : null,
              ),
            ],
          );
        },
      ),
    );
    controller.dispose();
    return reason;
  }

  Future<void> _onReopenWorkOrder(WorkOrderModel wo, UserModel user) async {
    final reason = await _showReopenSheet(context);
    if (!mounted || reason == null || reason.isEmpty) return;
    setState(() => _isSubmitting = true);
    try {
      await HandshakeActionController(
        context: context,
        workOrder: wo,
      ).reopenWorkOrder(user, reason);
    } finally {
      if (mounted) setState(() => _isSubmitting = false);
    }
  }

  bool _canReopen(WorkOrderModel wo, UserModel? user, MachineModel? machine) {
    if (user == null || wo.status != WorkOrderStatus.verifiedClosed) {
      return false;
    }
    try {
      WorkOrderSecurityGuard.validateReopen(user, machine);
      return true;
    } catch (_) {
      return false;
    }
  }

  bool _canEditRepair(WorkOrderModel wo, UserModel? user) {
    if (user == null) return false;
    if (wo.status != WorkOrderStatus.inProgress &&
        wo.status != WorkOrderStatus.pendingParts) {
      return false;
    }
    try {
      WorkOrderSecurityGuard.validateComplete(user, wo);
      return true;
    } catch (_) {
      return false;
    }
  }

  bool _canStartRepair(WorkOrderModel wo, UserModel? user) {
    if (user == null || wo.status != WorkOrderStatus.assigned) return false;
    try {
      WorkOrderSecurityGuard.validateStartRepair(user, wo);
      return true;
    } catch (_) {
      return false;
    }
  }

  Future<void> _onStartRepair(WorkOrderModel wo, UserModel user) async {
    setState(() => _isSubmitting = true);
    try {
      await HandshakeActionController(
        context: context,
        workOrder: wo,
      ).startRepair(user, onStarted: _startTimer);
    } finally {
      if (mounted) setState(() => _isSubmitting = false);
    }
  }

  Future<void> _onConfirmTestRun(WorkOrderModel wo, UserModel user) async {
    final notes = _testRunNotesController.text.trim();
    if (_testRunOutcome != 'fixed' && notes.isEmpty) {
      setState(() => _showTestRunValidationError = true);
      return;
    }
    setState(() {
      _showTestRunValidationError = false;
      _isSubmitting = true;
    });
    try {
      await HandshakeActionController(
        context: context,
        workOrder: wo,
      ).confirmTestRun(
        user,
        outcome: _testRunOutcome,
        comments: notes.isNotEmpty ? notes : null,
      );
    } finally {
      if (mounted) setState(() => _isSubmitting = false);
    }
  }

  Future<void> _onSelfAssignAndStart(WorkOrderModel wo, UserModel user) async {
    if (_isSubmitting) return;
    setState(() => _isSubmitting = true);
    try {
      await context.read<WorkOrderCubit>().selfAssignAndStart(
            wo.id,
            caller: user,
          );
      if (mounted) _startTimer();
    } finally {
      if (mounted) setState(() => _isSubmitting = false);
    }
  }

  String _testRunButtonLabel(BuildContext context) {
    switch (_testRunOutcome) {
      case 'needs_followup':
        return context.tr('cwo_hs_btn_followup');
      case 'not_fixed':
        return context.tr('cwo_hs_btn_notfixed');
      case 'fixed':
      default:
        return context.tr('cwo_hs_btn_fixed');
    }
  }

  IconData get _testRunButtonIcon {
    switch (_testRunOutcome) {
      case 'needs_followup':
        return Icons.reply_rounded;
      case 'not_fixed':
        return Icons.close_rounded;
      case 'fixed':
      default:
        return Icons.fact_check_rounded;
    }
  }

  bool _canSupervisorReview(
    WorkOrderModel wo,
    UserModel? user,
    MachineModel? machine,
  ) {
    if (user == null) return false;
    if (wo.assignedToTechnicianId != null &&
        wo.assignedToTechnicianId == user.id) {
      return false;
    }
    final role = user.role;
    final isOwnDept =
        user.allDepartments.isNotEmpty &&
        machine != null &&
        user.ownsDepartment(machine.department);
    final canLeadClose =
        (role.isMaintenanceLead &&
            (wo.status == WorkOrderStatus.verified ||
                wo.status == WorkOrderStatus.completed)) ||
        (role == UserRole.plantManager &&
            (wo.status == WorkOrderStatus.verified ||
                wo.status == WorkOrderStatus.completed)) ||
        (role.isProductionLead &&
            isOwnDept &&
            wo.status == WorkOrderStatus.verified);
    return canLeadClose;
  }

  Widget _timerPill(
    BuildContext context, {
    required IconData icon,
    required String label,
    Color? color,
  }) {
    final colors = CmmsColors.of(context);
    final fg = color ?? colors.ink;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: AppSpace.sm, vertical: 3),
      decoration: BoxDecoration(
        color: colors.surfaceAlt,
        borderRadius: AppRadius.pillAll,
        border: Border.all(color: colors.border),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 13, color: fg),
          const SizedBox(width: 4),
          Text(
            label,
            textDirection: TextDirection.ltr,
            style: AppText.caption(context).copyWith(
              color: fg,
              fontWeight: FontWeight.w700,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = CmmsColors.of(context);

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
        final authCubit = context.read<AuthCubit>();
        final currentUser = authCubit.currentUser;
        final isTech = authCubit.hasRole([UserRole.maintenanceTech]);
        final isTechActiveRepair = _canEditRepair(wo, currentUser);
        final isSupervisorAssign =
            wo.status == WorkOrderStatus.open &&
            (currentUser?.role.isMaintenanceLead ?? false);
        final isTechStart = _canStartRepair(wo, currentUser);
        final machine = woFindMachine(context, wo.machineId);
        final isOperatorTestRun =
            wo.status == WorkOrderStatus.completed &&
            currentUser != null &&
            currentUser.role.isProductionSide &&
            ((currentUser.role == UserRole.operator &&
                    currentUser.allDepartments.isEmpty) ||
                (machine != null &&
                    currentUser.ownsDepartment(machine.department)));
        final isSupervisorReview = _canSupervisorReview(
          wo,
          currentUser,
          machine,
        );
        final canReopenWo = _canReopen(wo, currentUser, machine);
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

        final partsCount = wo.spareParts.fold<int>(
          0,
          (sum, p) => sum + p.quantityUsed,
        );

        final timerChips = <Widget>[
          if (!isCompleted && wo.type == WorkOrderType.breakdown)
            LiveDowntimeCounterWidget.fromWorkOrder(wo),
          if (wo.status == WorkOrderStatus.inProgress)
            _timerPill(
              context,
              icon: Icons.build_outlined,
              label: _formattedTimer,
              color: colors.brand,
            ),
          if (partsCount > 0)
            _timerPill(
              context,
              icon: Icons.inventory_2_outlined,
              label: '$partsCount',
            ),
        ];

        Widget? bottomBar;
        if (isSupervisorAssign && currentUser != null) {
          bottomBar = StickyActionBar(
            secondary: AppButton.tonal(
              key: const Key('cwo_hs_self_assign_btn'),
              label: context.isArabic
                  ? 'استلام الإصلاح بنفسي'
                  : 'Take & Start Repair',
              icon: Icons.handyman_rounded,
              loading: _isSubmitting,
              large: true,
              expanded: true,
              fitLabel: true,
              onPressed: _isSubmitting
                  ? null
                  : () => _onSelfAssignAndStart(wo, currentUser),
            ),
            primary: AppButton.primary(
              key: const Key('cwo_hs_assign_btn'),
              label: context.tr('cwo_hs_assign_btn'),
              icon: Icons.person_add_alt_1_rounded,
              large: true,
              expanded: true,
              fitLabel: true,
              onPressed: _isSubmitting
                  ? null
                  : () => AssignTechnicianDialog.show(context, wo),
            ),
          );
        } else if (isTechStart && currentUser != null) {
          bottomBar = StickyActionBar(
            primary: AppButton.primary(
              key: const Key('cwo_hs_start_btn'),
              label: _isSubmitting
                  ? context.tr('cwo_hs_starting')
                  : context.tr('cwo_hs_start_btn'),
              icon: Icons.play_arrow_rounded,
              loading: _isSubmitting,
              large: true,
              expanded: true,
              fitLabel: true,
              onPressed: _isSubmitting
                  ? null
                  : () => _onStartRepair(wo, currentUser),
            ),
          );
        } else if (isTechActiveRepair) {
          bottomBar = RepairActionBar(
            readyToComplete: progress.missingKeys.isEmpty,
            loading: _isSubmitting,
            onCompletePressed: () =>
                _onFinishRepairPressed(wo, progress.missingKeys),
            onPendingPartsPressed: () => _onPendingPartsOrResume(wo),
            secondaryLabel: wo.status == WorkOrderStatus.pendingParts
                ? context.tr('pp_resume_btn')
                : context.tr('repair_pending_parts_bar_btn'),
          );
        } else if (isOperatorTestRun) {
          bottomBar = StickyActionBar(
            primary: AppButton.primary(
              key: const Key('cwo_hs_test_run_btn'),
              label: _isSubmitting
                  ? context.tr('cwo_hs_submitting')
                  : _testRunButtonLabel(context),
              icon: _testRunButtonIcon,
              loading: _isSubmitting,
              large: true,
              expanded: true,
              fitLabel: true,
              onPressed: _isSubmitting
                  ? null
                  : () => _onConfirmTestRun(wo, currentUser),
            ),
          );
        } else if (isSupervisorReview && currentUser != null) {
          bottomBar = StickyActionBar(
            secondary: AppButton.danger(
              key: const Key('review_reject_btn'),
              label: context.tr('review_reject_bar_btn'),
              semanticsLabel: context.tr('review_reject_btn'),
              icon: Icons.undo_rounded,
              large: true,
              expanded: true,
              fitLabel: true,
              onPressed: _isSubmitting
                  ? null
                  : () => _onSupervisorReject(wo, currentUser),
            ),
            primary: AppButton.primary(
              key: const Key('review_approve_btn'),
              label: context.tr('review_approve_btn'),
              icon: Icons.verified_rounded,
              loading: _isSubmitting,
              large: true,
              expanded: true,
              fitLabel: true,
              onPressed: _isSubmitting
                  ? null
                  : () => _onSupervisorApprove(wo, currentUser),
            ),
          );
        } else if (canReopenWo && currentUser != null) {
          bottomBar = StickyActionBar(
            primary: AppButton.outline(
              key: const Key('wo_reopen_btn'),
              label: context.isArabic ? 'إعادة فتح البلاغ' : 'Reopen Work Order',
              icon: Icons.replay_rounded,
              loading: _isSubmitting,
              large: true,
              expanded: true,
              fitLabel: true,
              onPressed: _isSubmitting
                  ? null
                  : () => _onReopenWorkOrder(wo, currentUser),
            ),
          );
        }

        return Scaffold(
          backgroundColor: colors.bg,
          bottomNavigationBar: bottomBar,
          body: Column(
            children: [
              WorkOrderPriorityHeaderCard(
                workOrder: wo,
                machine: machine,
                timerChips: timerChips,
              ),
              Expanded(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(
                    AppSpace.sm,
                    AppSpace.sm,
                    AppSpace.sm,
                    AppSpace.lg,
                  ),
                  child: _buildBody(
                    context,
                    wo,
                    isCompleted,
                    isTech,
                    isTechActiveRepair,
                    isSupervisorReview,
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildMaintenanceReceiptBanner(
    BuildContext context,
    WorkOrderModel wo,
  ) {
    final colors = CmmsColors.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final isArabic = context.isArabic;
    final ackAt = wo.acknowledgedAt;

    if (ackAt == null) {
      if (wo.status != WorkOrderStatus.open) {
        return const SizedBox.shrink();
      }
      return Container(
        key: const Key('wo_receipt_pending_banner'),
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpace.sm + 4,
          vertical: AppSpace.xs + 4,
        ),
        decoration: BoxDecoration(
          color: colors.warning.withValues(alpha: isDark ? 0.14 : 0.08),
          borderRadius: AppRadius.mdAll,
          border: Border.all(color: colors.warning.withValues(alpha: 0.35)),
        ),
        child: Row(
          children: [
            Icon(Icons.visibility_off_outlined, size: 16, color: colors.warning),
            const SizedBox(width: AppSpace.xs + 2),
            Expanded(
              child: Text(
                isArabic
                    ? 'بانتظار فتح واستلام البلاغ من مشرف الصيانة'
                    : 'Awaiting maintenance supervisor receipt',
                style: AppText.caption(context).copyWith(
                  color: colors.warning,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ],
        ),
      );
    }

    final localAck = ackAt.toLocal();
    final timeStr =
        '${localAck.year}-${localAck.month.toString().padLeft(2, '0')}-${localAck.day.toString().padLeft(2, '0')} '
        '${localAck.hour.toString().padLeft(2, '0')}:${localAck.minute.toString().padLeft(2, '0')}';
    final ackById = wo.acknowledgedById;
    final ackByName = ackById != null
        ? UserDirectoryHelper.resolveName(ackById)
        : null;
    final diffMin = localAck.difference(wo.createdAt.toLocal()).inMinutes;
    final responseNote = diffMin >= 0
        ? (isArabic ? 'بعد $diffMin د' : 'after ${diffMin}m')
        : null;

    final subtitleParts = <String>[
      if (ackByName != null && ackByName.isNotEmpty) ackByName,
      timeStr,
      if (responseNote != null) responseNote,
    ];

    return Container(
      key: const Key('wo_receipt_acknowledged_banner'),
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpace.sm + 4,
        vertical: AppSpace.xs + 4,
      ),
      decoration: BoxDecoration(
        color: colors.success.withValues(alpha: isDark ? 0.16 : 0.09),
        borderRadius: AppRadius.mdAll,
        border: Border.all(color: colors.success.withValues(alpha: 0.35)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 1),
            child: Icon(
              Icons.mark_chat_read_outlined,
              size: 16,
              color: colors.success,
            ),
          ),
          const SizedBox(width: AppSpace.xs + 2),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  isArabic
                      ? 'تم استلام البلاغ من الصيانة'
                      : 'Received by Maintenance',
                  style: AppText.caption(context).copyWith(
                    color: colors.success,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  subtitleParts.join(' · '),
                  style: AppText.caption(context).copyWith(
                    color: colors.ink,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildBody(
    BuildContext context,
    WorkOrderModel wo,
    bool isCompleted,
    bool isTech,
    bool isTechActiveRepair,
    bool isSupervisorReview,
  ) {
    final colors = CmmsColors.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final rejectionNotes = wo.latestRejectionNotes;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        WorkOrderStatusTimelineBar(currentStatus: wo.status),
        const SizedBox(height: AppSpace.xs),
        _buildMaintenanceReceiptBanner(context, wo),
        const SizedBox(height: AppSpace.xs),
        if (wo.type == WorkOrderType.breakdown)
          SpecialtyTracksCard(
            workOrderId: wo.id,
            currentUser: context.read<AuthCubit>().currentUser,
            onTrackUpdated: () {
              if (mounted) {
                context.read<WorkOrderCubit>().loadWorkOrders();
              }
            },
          ),
        if (!isTechActiveRepair) ...[
          InteractiveWorkOrderActionCard(
            workOrder: wo,
            onRepairStarted: _startTimer,
            hideSupervisorReviewButtons: isSupervisorReview,
            hideActionButtons: true,
            testRunOutcome: _testRunOutcome,
            onTestRunOutcomeChanged: (v) => setState(() {
              _testRunOutcome = v;
              _showTestRunValidationError = false;
            }),
            testRunNotesController: _testRunNotesController,
            showTestRunValidationError: _showTestRunValidationError,
          ),
          const SizedBox(height: AppSpace.xs),
        ] else if (rejectionNotes != null &&
            rejectionNotes.trim().isNotEmpty) ...[
          Container(
            margin: const EdgeInsets.only(bottom: AppSpace.sm + 4),
            padding: const EdgeInsets.all(AppSpace.sm + 4),
            decoration: BoxDecoration(
              color: colors.danger.withValues(alpha: isDark ? 0.18 : 0.08),
              borderRadius: AppRadius.mdAll,
              border: Border.all(color: colors.danger.withValues(alpha: 0.4)),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(
                  Icons.warning_amber_rounded,
                  color: colors.danger,
                  size: AppIconSize.md,
                ),
                const SizedBox(width: AppSpace.sm),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        context.tr('cwo_hs_rejected_title'),
                        style: AppText.label(context).copyWith(
                          color: colors.danger,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        rejectionNotes,
                        style: AppText.caption(context)
                            .copyWith(color: colors.ink),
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
          canEditOverride: isTechActiveRepair,
          rootCauseController: _rootCauseController,
          actionsTakenController: _actionsTakenController,
          onOpenPartsPicker: () => _openPartsPicker(wo),
          repairSteps: _repairSteps,
          onStepsChanged: (steps) => setState(() => _repairSteps = steps),
          repairVoiceUrl: _repairVoiceUrl,
          onRepairVoiceUrlChanged: (url) =>
              setState(() => _repairVoiceUrl = url),
          failureCategories: _repairCategories,
          diagnosisHeaderSlot: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (wo.type == WorkOrderType.breakdown) ...[
                FailureCategorySelector(
                  selected: _repairCategories,
                  onChanged: (cats) {
                    setState(() {
                      _repairCategories = cats;
                      if (_failureCode != null && cats.isNotEmpty) {
                        final fc = FailureCodesRepository.findDefaultByCode(
                          _failureCode,
                        );
                        if (fc != null && !cats.contains(fc.category)) {
                          _failureCode = null;
                        }
                      }
                    });
                  },
                ),
                const SizedBox(height: AppSpace.sm + 4),
              ],
              FailureCodeDropdown(
                selectedCode: _failureCode ?? wo.failureCode,
                enabled: isTechActiveRepair,
                categoryFilter: _repairCategories,
                onSelected: (fc) => setState(() => _failureCode = fc.code),
              ),
            ],
          ),
          checklistSlot: wo.pmTemplateId != null
              ? PmChecklistSection(
                  workOrderId: wo.id,
                  templateId: wo.pmTemplateId!,
                  enabled: isTechActiveRepair &&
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
        const SizedBox(height: AppSpace.xs),
        AppButton.outline(
          key: const Key('cwo_toggle_audit_log_btn'),
          label: _showAuditLog
              ? context.tr('repair_hide_audit_log')
              : context.tr('repair_show_audit_log'),
          icon: _showAuditLog
              ? Icons.expand_less_rounded
              : Icons.history_rounded,
          expanded: true,
          onPressed: () => setState(() => _showAuditLog = !_showAuditLog),
        ),
        if (_showAuditLog) ...[
          const SizedBox(height: AppSpace.sm + 4),
          WorkOrderActivityTimelineWidget(
            activityLogs: wo.activityLogs,
            workOrder: wo,
          ),
        ],
      ],
    );
  }
}
