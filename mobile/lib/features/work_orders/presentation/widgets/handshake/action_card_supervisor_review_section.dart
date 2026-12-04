import 'package:flutter/material.dart';

import '../../../../../core/design/components/components.dart';
import '../../../../../core/design/tokens.dart';
import '../../../../../core/localization/app_strings.dart';
import '../../../../auth/domain/models/user_model.dart';
import '../../../data/failure_codes_repository.dart';
import '../../../domain/models/work_order_model.dart';

/// Opens the standardized keyboard-safe reject-reason [AppSheet] preserving
/// `Key('review_reject_reason_field')` and `Key('review_reject_confirm_btn')`.
Future<String?> showSupervisorRejectSheet(BuildContext context) async {
  final controller = TextEditingController();
  final reason = await showModalBottomSheet<String>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Colors.transparent,
    builder: (sheetCtx) => StatefulBuilder(
      builder: (ctx, setModalState) {
        final valid = controller.text.trim().isNotEmpty;
        return AppSheet(
          title: ctx.tr('review_reject_title'),
          body: TextField(
            key: const Key('review_reject_reason_field'),
            controller: controller,
            maxLines: 3,
            onChanged: (_) => setModalState(() {}),
            decoration: InputDecoration(
              hintText: ctx.tr('review_reject_hint'),
            ),
          ),
          actions: [
            AppButton.outline(
              label: ctx.tr('c_cancel'),
              onPressed: () => Navigator.of(ctx).pop(),
            ),
            AppButton.danger(
              key: const Key('review_reject_confirm_btn'),
              label: ctx.tr('review_reject_confirm'),
              icon: Icons.undo_rounded,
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

/// Supervisor review section shown on completed / verified work orders.
/// Hidden automatically when the current user is the assigned technician.
///
/// When [hideActionButtons] is true (used on [WorkOrderDetailScreen] where the
/// bottom [StickyActionBar] holds the approve/reject buttons), renders only the
/// review summary without duplicate buttons.
class ActionCardSupervisorReviewSection extends StatelessWidget {
  final WorkOrderModel workOrder;
  final UserModel currentUser;
  final bool isProcessing;
  final VoidCallback onApproveAndClose;
  final ValueChanged<String> onReject;
  final bool hideActionButtons;

  const ActionCardSupervisorReviewSection({
    super.key,
    required this.workOrder,
    required this.currentUser,
    required this.isProcessing,
    required this.onApproveAndClose,
    required this.onReject,
    this.hideActionButtons = false,
  });

  Future<void> _openRejectSheet(BuildContext context) async {
    final reason = await showSupervisorRejectSheet(context);
    if (reason != null && reason.isNotEmpty) {
      onReject(reason);
    }
  }

  @override
  Widget build(BuildContext context) {
    // Reviewer must differ from assignee
    if (workOrder.assignedToTechnicianId != null &&
        workOrder.assignedToTechnicianId == currentUser.id) {
      return const SizedBox.shrink();
    }

    final fc = FailureCodesRepository.findDefaultByCode(workOrder.failureCode);

    return Column(
      key: const Key('supervisor_review_section'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (workOrder.failureCode != null &&
            workOrder.failureCode!.isNotEmpty)
          KeyValueRow(
            icon: Icons.category_outlined,
            label: context.tr('fc_label'),
            value: fc != null
                ? fc.label(context.isArabic)
                : workOrder.failureCode!,
            trailing: fc != null
                ? Text(
                    workOrder.failureCode!,
                    textDirection: TextDirection.ltr,
                    style: Theme.of(context).textTheme.bodySmall,
                  )
                : null,
            showDivider: true,
          ),
        if (workOrder.rootCause != null &&
            workOrder.rootCause!.trim().isNotEmpty)
          KeyValueRow(
            icon: Icons.search_rounded,
            label: context.tr('cwo_root_cause'),
            value: workOrder.rootCause!,
            showDivider: workOrder.downtimeMinutes != null,
          ),
        if (workOrder.downtimeMinutes != null)
          KeyValueRow(
            icon: Icons.timer_outlined,
            label: context.tr('repair_downtime_label'),
            value: context.trArgs('review_downtime_val', {
              'm': '${workOrder.downtimeMinutes}',
            }),
          ),
        if (!hideActionButtons) ...[
          const SizedBox(height: AppSpace.md),
          AppButton.primary(
            key: const Key('review_approve_btn'),
            label: context.tr('review_approve_btn'),
            icon: Icons.verified_rounded,
            loading: isProcessing,
            expanded: true,
            large: true,
            onPressed: isProcessing ? null : onApproveAndClose,
          ),
          const SizedBox(height: AppSpace.sm),
          AppButton.danger(
            key: const Key('review_reject_btn'),
            label: context.tr('review_reject_btn'),
            icon: Icons.undo_rounded,
            expanded: true,
            onPressed: isProcessing ? null : () => _openRejectSheet(context),
          ),
        ],
      ],
    );
  }
}
