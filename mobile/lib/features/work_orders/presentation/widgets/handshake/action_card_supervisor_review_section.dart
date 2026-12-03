import 'package:flutter/material.dart';

import '../../../../../core/localization/app_strings.dart';
import '../../../../../core/theme/c_palette.dart';
import '../../../../../core/utils/bidi_text.dart';
import '../../../../../core/widgets/c_kit.dart';
import '../../../../auth/domain/models/user_model.dart';
import '../../../data/failure_codes_repository.dart';
import '../../../domain/models/work_order_model.dart';

/// Supervisor review section shown on completed / verified work orders.
/// Hidden automatically when the current user is the assigned technician.
class ActionCardSupervisorReviewSection extends StatelessWidget {
  final WorkOrderModel workOrder;
  final UserModel currentUser;
  final bool isProcessing;
  final VoidCallback onApproveAndClose;
  final ValueChanged<String> onReject;

  const ActionCardSupervisorReviewSection({
    super.key,
    required this.workOrder,
    required this.currentUser,
    required this.isProcessing,
    required this.onApproveAndClose,
    required this.onReject,
  });

  Future<void> _openRejectSheet(BuildContext context) async {
    final controller = TextEditingController();
    final reason = await showCSheet<String>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) {
          final valid = controller.text.trim().isNotEmpty;
          return Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  const CIconTile(
                    icon: Icons.undo_rounded,
                    color: CPalette.critical,
                    size: 44,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      ctx.tr('review_reject_title'),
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
              TextField(
                key: const Key('review_reject_reason_field'),
                controller: controller,
                maxLines: 3,
                onChanged: (_) => setModalState(() {}),
                decoration: cInputDecoration(
                  ctx,
                  hint: ctx.tr('review_reject_hint'),
                ),
              ),
              const SizedBox(height: 16),
              CGradientButton(
                key: const Key('review_reject_confirm_btn'),
                label: ctx.tr('review_reject_confirm'),
                icon: Icons.undo_rounded,
                solidColor: CPalette.critical,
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
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: cFieldColor(context),
            borderRadius: BorderRadius.circular(16),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (workOrder.failureCode != null &&
                  workOrder.failureCode!.isNotEmpty) ...[
                Text(
                  context.tr('fc_label'),
                  style: TextStyle(
                    color: cMutedColor(context),
                    fontSize: 11.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  fc != null
                      ? fc.label(context.isArabic)
                      : workOrder.failureCode!,
                  style: TextStyle(
                    color: cTitleColor(context),
                    fontSize: 13.5,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                Text(
                  workOrder.failureCode!,
                  textDirection: TextDirection.ltr,
                  style: TextStyle(
                    color: cMutedColor(context),
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 8),
              ],
              if (workOrder.rootCause != null &&
                  workOrder.rootCause!.trim().isNotEmpty) ...[
                Text(
                  context.tr('cwo_root_cause'),
                  style: TextStyle(
                    color: cMutedColor(context),
                    fontSize: 11.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  workOrder.rootCause!,
                  textDirection: textDirectionFor(workOrder.rootCause!),
                  style: TextStyle(
                    color: cTitleColor(context),
                    fontSize: 13.5,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 8),
              ],
              if (workOrder.downtimeMinutes != null) ...[
                Text(
                  context.tr('repair_downtime_label'),
                  style: TextStyle(
                    color: cMutedColor(context),
                    fontSize: 11.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  context.trArgs('review_downtime_val', {
                    'm': '${workOrder.downtimeMinutes}',
                  }),
                  style: TextStyle(
                    color: cTitleColor(context),
                    fontSize: 13.5,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 14),
        CGradientButton(
          key: const Key('review_approve_btn'),
          label: context.tr('review_approve_btn'),
          icon: Icons.verified_rounded,
          solidColor: CPalette.done,
          loading: isProcessing,
          onPressed: isProcessing ? null : onApproveAndClose,
        ),
        const SizedBox(height: 10),
        CSoftButton(
          key: const Key('review_reject_btn'),
          label: context.tr('review_reject_btn'),
          icon: Icons.undo_rounded,
          foreground: CPalette.critical,
          onPressed: isProcessing ? null : () => _openRejectSheet(context),
        ),
      ],
    );
  }
}
