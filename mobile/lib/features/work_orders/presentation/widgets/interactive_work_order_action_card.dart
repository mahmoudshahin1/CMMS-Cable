import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../domain/logic/order_rights.dart';
import '../../../../core/design/app_typography.dart';
import '../../../../core/design/cmms_colors.dart';
import '../../../../core/design/components/components.dart';
import '../../../../core/design/status_styles.dart';
import '../../../../core/design/tokens.dart';
import '../../../../core/localization/app_strings.dart';
import '../../../auth/domain/models/user_model.dart';
import '../../../auth/presentation/cubit/auth_cubit.dart';
import '../../../auth/presentation/cubit/auth_state.dart';
import '../../domain/enums/work_order_status.dart';
import '../../domain/models/work_order_model.dart';
import '../start_repair.dart';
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
  final bool hideSupervisorReviewButtons;
  final bool hideActionButtons;
  final String? testRunOutcome;
  final ValueChanged<String>? onTestRunOutcomeChanged;
  final TextEditingController? testRunNotesController;
  final bool showTestRunValidationError;

  const InteractiveWorkOrderActionCard({
    super.key,
    required this.workOrder,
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
    final controller = HandshakeActionController(
      context: context,
      workOrder: widget.workOrder,
    );

    // Step 2: Maintenance Lead starts at once; assigning a technician is optional.
    if (status == WorkOrderStatus.open && canAssignOrders(user)) {
      return ActionCardSupervisorAssignSection(
        workOrder: widget.workOrder,
        currentUser: user,
        isProcessing: _isProcessing,
        hideActionButtons: widget.hideActionButtons,
        onStartRepair: () => _handleAction(() async {
          await startRepairNow(context, widget.workOrder, user);
        }),
      );
    }

    // Step 3: whoever it was given to starts the repair
    if (status == WorkOrderStatus.assigned &&
        widget.workOrder.assignedToTechnicianId == user.id) {
      return ActionCardTechRepairSection(
        isProcessing: _isProcessing,
        hideActionButtons: widget.hideActionButtons,
        onStartRepair: () => _handleAction(() => controller.startRepair(user)),
      );
    }

    // Step 4: Production side (Operator / Production Supervisor / Engineer) Confirms Test Run
    final testRunMachine = woFindMachine(context, widget.workOrder.machineId);
    if (canConfirmTest(widget.workOrder, user, testRunMachine)) {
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
    if (canReviewOrder(widget.workOrder, user, testRunMachine)) {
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
