import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../flows/flow_trail_card.dart';
import '../../../../core/config/app_config.dart';
import '../../../../core/di/service_locator.dart';
import '../../../../core/errors/friendly_error.dart';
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
import '../../domain/logic/order_rights.dart';
import '../../domain/logic/work_order_security_guard.dart';
import '../../domain/logic/repair_rights.dart';
import '../../domain/models/repair_step_model.dart';
import '../../domain/models/spare_part_model.dart';
import '../../domain/models/specialty_track_item.dart';
import '../../domain/models/work_order_model.dart';
import '../../data/spare_parts_catalog_repository.dart';
import '../cubit/work_order_cubit.dart';
import '../cubit/work_order_state.dart';
import '../widgets/assign_technician_dialog.dart';
import '../widgets/specialty_tracks_card.dart';
import '../widgets/comments/wo_comments_section.dart';
import '../widgets/handshake/action_card_supervisor_review_section.dart';
import '../widgets/handshake/handshake_action_controller.dart';
import '../widgets/interactive_work_order_action_card.dart';
import '../widgets/live_downtime_counter_widget.dart';
import '../widgets/parts_picker/spare_parts_picker_sheet.dart';
import '../widgets/photos/photo_picker_row.dart';
import '../widgets/pm/pm_checklist_section.dart';
import '../widgets/repair/downtime_field.dart';
import '../widgets/repair/failure_code_dropdown.dart';
import '../widgets/repair/pending_parts_sheet.dart';
import '../widgets/repair/repair_action_bar.dart';
import '../widgets/repair/repair_progress.dart';
import '../start_repair.dart';
import '../widgets/work_order_field_card.dart';
import '../widgets/repair/repair_timer.dart';
import '../widgets/repair/used_part_row.dart';
import '../widgets/wo_visuals.dart';
import '../widgets/work_order_activity_timeline_widget.dart';
import '../widgets/work_order_priority_header_card.dart';
import '../widgets/work_order_repair_form_section.dart';
import '../widgets/work_order_tracker.dart';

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
  final TextEditingController _rootCauseController = TextEditingController();
  final TextEditingController _actionsTakenController = TextEditingController();
  final TextEditingController _testRunNotesController = TextEditingController();
  String _testRunOutcome = 'fixed';
  bool _showTestRunValidationError = false;
  List<RepairStepModel> _repairSteps = const [];
  String? _repairVoiceUrl;
  bool _recording = false;
  String? _failureCode;

  /// The category of [_failureCode], when it was chosen here.
  String? _failureCategory;
  int? _downtimeMinutes;
  List<SpecialtyTrackItem> _tracks = const [];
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

  @override
  void dispose() {
    _rootCauseController.removeListener(_onFormChanged);
    _actionsTakenController.removeListener(_onFormChanged);
    _rootCauseController.dispose();
    _actionsTakenController.dispose();
    _testRunNotesController.dispose();
    super.dispose();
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

  /// Straight to the server: the store must know at once that it is back.
  Future<void> _returnPart(WorkOrderModel wo, SparePartModel part) async {
    final quantity = await showReturnPartSheet(context, part);
    if (quantity == null || !mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    final orders = context.read<WorkOrderCubit>();
    final colors = CmmsColors.of(context);
    final isAr = context.isArabic;
    String text;
    var color = colors.success;
    try {
      await getIt<SparePartsCatalogRepository>().returnPart(part.id, quantity);
      await orders.refreshOrder(wo.id);
      text = isAr ? 'القطعة رجعت للمخزن.' : 'The part is back in the store.';
    } catch (e) {
      color = colors.danger;
      text = friendlyError(e, isAr);
    }
    messenger.showSnackBar(
      SnackBar(
        content: Text(text),
        behavior: SnackBarBehavior.floating,
        backgroundColor: color,
      ),
    );
  }

  /// Whoever has the repair, or a half of it, gives parts back until it is closed.
  bool _canReturnParts(WorkOrderModel wo, UserModel? user) =>
      user != null &&
      wo.status != WorkOrderStatus.verifiedClosed &&
      (AppConfig.instance.can('parts_manage', orElse: false) ||
          canExecuteRepairs(user) &&
              (user.role.isMaintenanceLead || didRepair(user, wo, _tracks)));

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
    final hold = await showPendingPartsSheet(context);
    if (!mounted || hold == null) return;
    setState(() => _isSubmitting = true);
    try {
      await context.read<WorkOrderCubit>().setPendingParts(
            wo.id,
            note: hold.note,
            reason: hold.reason,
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

    setState(() => _isSubmitting = true);
    try {
      final currentUser = context.read<AuthCubit>().currentUser;
      final done = await context.read<WorkOrderCubit>().completeWorkOrder(
            wo.id,
            rootCause: _rootCauseController.text.trim(),
            actionsTaken: _actionsTakenController.text.trim(),
            repairSteps: _repairSteps,
            repairVoiceUrl: _repairVoiceUrl,
            failureCode: _failureCode,
            failureCategories: _categoriesFor(wo),
            downtimeMinutes: _downtimeMinutes,
            caller: currentUser,
          );
      if (!mounted || !done) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(context.tr('cwo_snack_repair_done'))),
      );
    } finally {
      if (mounted) setState(() => _isSubmitting = false);
    }
  }

  bool _worksOn(WorkOrderModel wo) {
    final user = context.read<AuthCubit>().currentUser;
    return user != null && canExecuteRepairs(user) &&
        (wo.assignedToTechnicianId == user.id || _tracks.any((t) => t.assignedTo == user.id));
  }

  /// Production knows how its own machine runs.
  bool _runsMachine(WorkOrderModel wo) {
    final user = context.read<AuthCubit>().currentUser;
    final department = woFindMachine(context, wo.machineId)?.departmentCode;
    return user != null && department != null &&
        AppConfig.instance.can('order_test', orElse: false) &&
        user.allDepartmentCodes.contains(department);
  }

  /// The chosen code says what kind of fault it really was, next to what was
  /// reported. Null leaves the reported kind as it is.
  List<String>? _categoriesFor(WorkOrderModel wo) {
    final category = _failureCategory ??
        FailureCodesRepository.findDefaultByCode(_failureCode)?.category;
    return category == null ? null : {...wo.failureCategories, category}.toList();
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
      ).startRepair(user);
    } finally {
      if (mounted) setState(() => _isSubmitting = false);
    }
  }

  Future<void> _onConfirmAndClose(WorkOrderModel wo, UserModel user) async {
    final isAr = context.isArabic;
    final sure = await showAppSheet<bool>(
      context,
      title: isAr ? 'الماكينة شغالة؟' : 'Does the machine work?',
      body: (sheet) => Text(
        isAr
            ? 'هنسجل إنها اتجربت وشغالة، والبلاغ هيتقفل.'
            : 'It is recorded as tried and working, and the report is closed.',
        style: AppText.body(sheet),
      ),
      actions: [
        AppButton.primary(
          key: const Key('test_and_close_confirm'),
          label: isAr ? 'أيوه، اقفل البلاغ' : 'Yes, close the report',
          expanded: true,
          onPressed: () => Navigator.of(context).pop(true),
        ),
      ],
    );
    if (sure != true || !mounted) return;
    setState(() => _isSubmitting = true);
    try {
      await HandshakeActionController(
        context: context,
        workOrder: wo,
      ).confirmAndClose(user);
    } finally {
      if (mounted) setState(() => _isSubmitting = false);
    }
  }

  /// Both rights in one hand: trying the machine and closing are one step.
  bool _canTestAndClose(
    WorkOrderModel wo,
    UserModel user,
    MachineModel? machine,
  ) =>
      canConfirmTest(wo, user, machine) &&
      !didRepair(user, wo, _tracks) &&
      canReviewOrder(
        wo.copyWith(status: WorkOrderStatus.verified),
        user,
        machine,
      );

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
      await startRepairNow(context, wo, user);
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
    return user != null && canReviewOrder(wo, user, machine);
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
      // A refusal or a reload does not take the order off the page.
      buildWhen: (_, next) => next is WorkOrderLoaded,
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
        final mayGiveOut = AppConfig.instance.technicianAssign;
        final isSupervisorAssign =
            wo.status == WorkOrderStatus.open &&
            currentUser != null &&
            canAssignOrders(currentUser) &&
            (mayGiveOut || (canExecuteRepairs(currentUser) && !isOtherTrade(wo, currentUser)));
        final isTechStart = _canStartRepair(wo, currentUser);
        final machine = woFindMachine(context, wo.machineId);
        final isOperatorTestRun = currentUser != null && canConfirmTest(wo, currentUser, machine);
        final byTrades = finishedByTrades(_tracks);
        final canTestAndClose = isOperatorTestRun &&
            _testRunOutcome == 'fixed' &&
            _canTestAndClose(wo, currentUser, machine);
        final isSupervisorReview = _tracks.every((t) => t.isDone) &&
            _canSupervisorReview(wo, currentUser, machine);
        final canChangeTechnician = mayGiveOut &&
            wo.status == WorkOrderStatus.assigned &&
            currentUser != null &&
            canAssignOrders(currentUser);
        final canReopenWo = _canReopen(wo, currentUser, machine);
        final isPreventive = wo.type == WorkOrderType.preventive;

        final progress = repairProgress(
          wo,
          isPreventive: isPreventive,
          rootCauseOverride: _rootCauseController.text,
          actionsTakenOverride: _actionsTakenController.text,
          failureCodeOverride: _failureCode ?? wo.failureCode,
          requireFailureCode: AppConfig.instance.requireFailureCode,
          requireRootCause: AppConfig.instance.requireRootCause,
          pmChecklistComplete:
              !isPreventive || wo.pmTemplateId == null || _pmChecklistComplete,
        );

        final partsCount = wo.spareParts.length;
        final timerChips = <Widget>[
          if (!isCompleted && wo.type == WorkOrderType.breakdown)
            LiveDowntimeCounterWidget.fromWorkOrder(wo),
          if (wo.status == WorkOrderStatus.inProgress && wo.startedAt != null)
            RepairTimer(
              startedAt: wo.startedAt!,
              builder: (context, elapsed) => _timerPill(
                context,
                icon: Icons.build_outlined,
                label: elapsed,
                color: colors.brand,
              ),
            ),
          if (partsCount > 0)
            _timerPill(
              context,
              icon: Icons.inventory_2_outlined,
              label: '$partsCount',
            ),
        ];

        final changeTechnician = AppButton.outline(
          key: const Key('change_technician_btn'),
          label: context.isArabic ? 'غيّر الفني' : 'Change technician',
          icon: Icons.swap_horiz_rounded,
          large: true,
          expanded: true,
          fitLabel: true,
          onPressed: _isSubmitting
              ? null
              : () => AssignTechnicianDialog.show(context, wo),
        );

        Widget? bottomBar;
        if (isSupervisorAssign) {
          // The repair begins at once; giving it to somebody is there for who wants to.
          final begins = canExecuteRepairs(currentUser) && !isOtherTrade(wo, currentUser);
          final start = AppButton.primary(
            key: const Key('cwo_hs_self_assign_btn'),
            label: context.isArabic ? 'ابدأ الإصلاح' : 'Start the repair',
            icon: Icons.play_arrow_rounded,
            loading: _isSubmitting,
            large: true,
            expanded: true,
            fitLabel: true,
            onPressed: _isSubmitting ? null : () => _onSelfAssignAndStart(wo, currentUser),
          );
          final assign = (begins ? AppButton.outline : AppButton.primary)(
            key: const Key('cwo_hs_assign_btn'),
            label: begins
                ? (context.isArabic ? 'وزّع على فني' : 'Give to a technician')
                : context.tr('cwo_hs_assign_btn'),
            icon: Icons.person_add_alt_1_rounded,
            large: true,
            expanded: true,
            fitLabel: true,
            onPressed: _isSubmitting ? null : () => AssignTechnicianDialog.show(context, wo),
          );
          bottomBar = StickyActionBar(
            secondary: begins && mayGiveOut ? assign : null,
            primary: begins ? start : assign,
          );
        } else if (isTechStart && currentUser != null) {
          bottomBar = StickyActionBar(
            secondary: canChangeTechnician ? changeTechnician : null,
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
        } else if (canChangeTechnician) {
          bottomBar = StickyActionBar(
            secondary: !canExecuteRepairs(currentUser) || isOtherTrade(wo, currentUser)
                ? null
                : AppButton.tonal(
                    key: const Key('cwo_hs_self_assign_btn'),
                    label: context.isArabic ? 'ابدأ أنا' : 'Start it myself',
                    icon: Icons.play_arrow_rounded,
                    loading: _isSubmitting,
                    large: true,
                    expanded: true,
                    fitLabel: true,
                    onPressed: _isSubmitting ? null : () => _onSelfAssignAndStart(wo, currentUser),
                  ),
            primary: changeTechnician,
          );
        } else if (isTechActiveRepair) {
          bottomBar = RepairActionBar(
            readyToComplete: progress.missingKeys.isEmpty,
            loading: _isSubmitting,
            recording: _recording,
            onCompletePressed: byTrades
                ? null
                : () => _onFinishRepairPressed(wo, progress.missingKeys),
            onPendingPartsPressed: wo.status == WorkOrderStatus.pendingParts ||
                    AppConfig.instance.allowPendingParts
                ? () => _onPendingPartsOrResume(wo)
                : null,
            secondaryLabel: wo.status == WorkOrderStatus.pendingParts
                ? context.tr('pp_resume_btn')
                : context.tr('repair_pending_parts_bar_btn'),
          );
        } else if (canTestAndClose) {
          bottomBar = StickyActionBar(
            primary: AppButton.primary(
              key: const Key('test_and_close_btn'),
              label: context.isArabic
                  ? 'شغالة، اقفل البلاغ'
                  : 'It works, close the report',
              icon: Icons.verified_rounded,
              loading: _isSubmitting,
              large: true,
              expanded: true,
              fitLabel: true,
              onPressed: _isSubmitting
                  ? null
                  : () => _onConfirmAndClose(wo, currentUser),
            ),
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
                    byTrades,
                  ),
                ),
              ),
            ],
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
    bool isSupervisorReview,
    bool byTrades,
  ) {
    final colors = CmmsColors.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final rejectionNotes = wo.latestRejectionNotes;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        WorkOrderTracker(workOrder: wo),
        const SizedBox(height: AppSpace.xs),
        WorkOrderFieldCard(
          workOrder: wo,
          canRun: _worksOn(wo) || _runsMachine(wo),
          hasHoldButton: isTechActiveRepair,
          handOverTo: handOverTarget(wo, context.read<AuthCubit>().currentUser),
          onChanged: () => context.read<WorkOrderCubit>().refreshOrder(wo.id),
        ),
        FlowTrailCard(
          subject: 'order',
          subjectId: wo.id,
          revision: (wo.status, wo.version),
          onAnswered: () => context.read<WorkOrderCubit>().refreshOrder(wo.id),
        ),
        if (wo.type == WorkOrderType.breakdown)
          SpecialtyTracksCard(
            workOrderId: wo.id,
            currentUser: context.read<AuthCubit>().currentUser,
            revision: (wo.status, wo.version),
            onTracksLoaded: (tracks) => setState(() => _tracks = tracks),
            onTrackUpdated: () {
              if (mounted) context.read<WorkOrderCubit>().refreshOrder(wo.id);
            },
          ),
        if (!isTechActiveRepair) ...[
          InteractiveWorkOrderActionCard(
            workOrder: wo,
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
          onReturnPart: _canReturnParts(wo, context.read<AuthCubit>().currentUser)
              ? (part) => _returnPart(wo, part)
              : null,
          finishedByTrades: byTrades,
          repairSteps: _repairSteps,
          onStepsChanged: (steps) => setState(() => _repairSteps = steps),
          repairVoiceUrl: _repairVoiceUrl,
          onRepairVoiceUrlChanged: (url) =>
              setState(() => _repairVoiceUrl = url),
          onRecording: (busy) {
            if (mounted) setState(() => _recording = busy);
          },
          failureCategories: _categoriesFor(wo) ?? wo.failureCategories,
          diagnosisHeaderSlot: FailureCodeDropdown(
            selectedCode: _failureCode ?? wo.failureCode,
            enabled: isTechActiveRepair,
            firstCategories: wo.failureCategories,
            onSelected: (fc) => setState(() {
              _failureCode = fc.code;
              _failureCategory = fc.category;
            }),
          ),
          downtimeSlot: wo.type == WorkOrderType.breakdown ||
                  wo.type == WorkOrderType.corrective
              ? DowntimeField(
                  reportedAt: wo.createdAt,
                  onChanged: (minutes) => _downtimeMinutes = minutes,
                )
              : null,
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
