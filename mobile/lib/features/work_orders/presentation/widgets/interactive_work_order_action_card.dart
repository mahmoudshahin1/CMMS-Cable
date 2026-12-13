import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../core/design/app_typography.dart';
import '../../../../core/design/cmms_colors.dart';
import '../../../../core/design/components/components.dart';
import '../../../../core/design/status_styles.dart';
import '../../../../core/design/tokens.dart';
import '../../../../core/localization/app_strings.dart';
import '../../../auth/domain/enums/user_role.dart';
import '../../../auth/domain/models/user_model.dart';
import '../../../auth/presentation/cubit/auth_cubit.dart';
import '../../../auth/presentation/cubit/auth_state.dart';
import '../../domain/enums/work_order_status.dart';
import '../../domain/models/work_order_model.dart';
import 'handshake/action_card_operator_test_run_section.dart';
import 'handshake/action_card_supervisor_assign_section.dart';
import 'handshake/action_card_supervisor_review_section.dart';
import 'handshake/action_card_tech_repair_section.dart';
import 'handshake/action_card_waiting_notice_section.dart';
import 'handshake/handshake_action_controller.dart';
import 'wo_visuals.dart';

/// "Current step" panel orchestrating the 5-Step Maintenance Handshake.
class InteractiveWorkOrderActionCard extends StatefulWidget {
  final WorkOrderModel workOrder;
  final VoidCallback? onRepairStarted;
  final VoidCallback? onCompleteRepairRequested;
  final bool hideSupervisorReviewButtons;
  final bool hideActionButtons;
  final String? testRunOutcome;
  final ValueChanged<String>? onTestRunOutcomeChanged;
  final TextEditingController? testRunNotesController;
  final bool showTestRunValidationError;

  const InteractiveWorkOrderActionCard({
    super.key,
    required this.workOrder,
    this.onRepairStarted,
    this.onCompleteRepairRequested,
    this.hideSupervisorReviewButtons = false,
    this.hideActionButtons = false,
    this.testRunOutcome,
    this.onTestRunOutcomeChanged,
    this.testRunNotesController,
    this.showTestRunValidationError = false,
  });

  @override
  State<InteractiveWorkOrderActionCard> createState() =>
      _InteractiveWorkOrderActionCardState();
}

class _InteractiveWorkOrderActionCardState
    extends State<InteractiveWorkOrderActionCard> {
  bool _isProcessing = false;

  Future<void> _handleAction(Future<void> Function() action) async {
    if (_isProcessing) return;
    setState(() => _isProcessing = true);
    try {
      await action();
    } finally {
      if (mounted) {
        setState(() => _isProcessing = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return BlocBuilder<AuthCubit, AuthState>(
      builder: (context, authState) {
        if (authState is! Authenticated) {
          return const SizedBox.shrink();
        }

        final user = authState.user;
        final status = widget.workOrder.status;
        final colors = CmmsColors.of(context);
        final statusStyle = WoStatusStyle.of(
          status,
          brightness: Theme.of(context).brightness,
        );

        return AppCard(
          variant: AppCardVariant.accentEdge,
          accentColor: statusStyle.fg,
          padding: const EdgeInsets.all(AppSpace.md),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Icon(
                    statusStyle.icon,
                    size: AppIconSize.md,
                    color: statusStyle.fg,
                  ),
                  const SizedBox(width: AppSpace.sm),
                  Expanded(
                    child: Text(
                      context.isArabic ? 'الخطوة الحالية' : 'Current step',
                      style: AppText.heading(context).copyWith(color: colors.ink),
                    ),
                  ),
                  const SizedBox(width: AppSpace.xs),
                  StatusChip.workOrder(context, status, compact: true),
                ],
              ),
              const SizedBox(height: AppSpace.sm + 4),
              _buildActionContent(context, status, user),
            ],
          ),
        );
      },
    );
  }

  Widget _buildActionContent(
    BuildContext context,
    WorkOrderStatus status,
    UserModel user,
  ) {
    final role = user.role;
    final controller = HandshakeActionController(
      context: context,
      workOrder: widget.workOrder,
    );

    // Step 2: Maintenance Lead Assigns or Self-Assigns
    if (status == WorkOrderStatus.open && role.isMaintenanceLead) {
      return ActionCardSupervisorAssignSection(
        workOrder: widget.workOrder,
        currentUser: user,
        isProcessing: _isProcessing,
        hideActionButtons: widget.hideActionButtons,
      );
    }

    // Step 3: Tech (or self-assigned Maintenance Lead) Starts or Completes Repair
    if ((status == WorkOrderStatus.assigned ||
            status == WorkOrderStatus.inProgress) &&
        (role == UserRole.maintenanceTech ||
            (role.isMaintenanceLead &&
                widget.workOrder.assignedToTechnicianId == user.id))) {
      return ActionCardTechRepairSection(
        workOrder: widget.workOrder,
        user: user,
        isProcessing: _isProcessing,
        hideActionButtons: widget.hideActionButtons,
        onStartRepair: () => _handleAction(
          () => controller.startRepair(user, onStarted: widget.onRepairStarted),
        ),
        onCompleteRepair: () => _handleAction(
          () => controller.completeRepair(
            user,
            onCompleteRequested: widget.onCompleteRepairRequested,
          ),
        ),
      );
    }

    // Step 4: Production side (Operator / Production Supervisor / Engineer) Confirms Test Run
    final testRunMachine = woFindMachine(context, widget.workOrder.machineId);
    final ownsTestRunDept =
        (role == UserRole.operator && user.allDepartments.isEmpty) ||
        (testRunMachine != null && user.ownsDepartment(testRunMachine.department));
    if (status == WorkOrderStatus.completed &&
        role.isProductionSide &&
        ownsTestRunDept) {
      return ActionCardOperatorTestRunSection(
        isProcessing: _isProcessing,
        hideActionButtons: widget.hideActionButtons,
        selectedOutcome: widget.testRunOutcome,
        onOutcomeChanged: widget.onTestRunOutcomeChanged,
        notesController: widget.testRunNotesController,
        showValidationError: widget.showTestRunValidationError,
        onConfirmTestRun: (outcome, comments) => _handleAction(
          () => controller.confirmTestRun(
            user,
            outcome: outcome,
            comments: comments,
          ),
        ),
      );
    }

    // Step 5: Lead Reviews (Approve & Close or Reject back to tech)
    final machine = woFindMachine(context, widget.workOrder.machineId);
    final isOwnDept =
        user.allDepartments.isNotEmpty &&
        machine != null &&
        user.ownsDepartment(machine.department);
    final notSelfAssigned =
        widget.workOrder.assignedToTechnicianId == null ||
        widget.workOrder.assignedToTechnicianId != user.id;
    final canReview =
        notSelfAssigned &&
        ((role.isMaintenanceLead &&
                (status == WorkOrderStatus.verified ||
                    status == WorkOrderStatus.completed)) ||
            (role == UserRole.plantManager &&
                (status == WorkOrderStatus.verified ||
                    status == WorkOrderStatus.completed)) ||
            (role.isProductionLead &&
                isOwnDept &&
                status == WorkOrderStatus.verified));
    if (canReview) {
      return ActionCardSupervisorReviewSection(
        workOrder: widget.workOrder,
        currentUser: user,
        isProcessing: _isProcessing,
        hideActionButtons:
            widget.hideActionButtons || widget.hideSupervisorReviewButtons,
        onApproveAndClose: () =>
            _handleAction(() => controller.approveAndClose(user)),
        onReject: (reason) =>
            _handleAction(() => controller.rejectCompletion(user, reason)),
      );
    }

    // Waiting Notice or Closed Complete
    return ActionCardWaitingNoticeSection(status: status);
  }
}
