import 'package:flutter/material.dart';

import '../../../../core/design/app_typography.dart';
import '../../../../core/design/cmms_colors.dart';
import '../../../../core/design/components/components.dart';
import '../../../../core/design/tokens.dart';
import '../../../../core/localization/app_strings.dart';
import '../../data/failure_codes_repository.dart';
import '../../domain/enums/work_order_status.dart';
import '../../domain/enums/work_order_type.dart';
import '../../domain/models/failure_category.dart';
import '../../domain/models/repair_step_model.dart';
import '../../domain/models/work_order_model.dart';
import 'repair/repair_section_card.dart';
import 'structured_repair_steps_section.dart';
import 'voice_note_recorder_widget.dart';

/// Renders the redesigned numbered repair sections:
/// 1 Diagnosis, 2 Actions, 3 Spare Parts, 4 PM Checklist (preventive only),
/// 5 Attachments, 6 Comments.
///
/// Editable task sections appear ONLY when [canEdit] is true (assigned
/// technician while WO is inProgress/pendingParts). For all other viewers,
/// completed sections are shown read-only as [KeyValueRow]s and empty task
/// sections are hidden; attachments viewing and comments remain available.
class WorkOrderRepairFormSection extends StatelessWidget {
  final WorkOrderModel workOrder;
  final bool isCompleted;
  final bool isTech;
  final bool? canEditOverride;
  final TextEditingController rootCauseController;
  final TextEditingController actionsTakenController;
  final VoidCallback onOpenPartsPicker;
  final List<RepairStepModel> repairSteps;
  final ValueChanged<List<RepairStepModel>> onStepsChanged;
  final String? repairVoiceUrl;
  final ValueChanged<String?> onRepairVoiceUrlChanged;
  final Widget? diagnosisHeaderSlot;
  final Widget? checklistSlot;
  final Widget? photosSlot;
  final Widget? commentsSlot;
  final List<String> failureCategories;

  const WorkOrderRepairFormSection({
    super.key,
    required this.workOrder,
    required this.isCompleted,
    required this.isTech,
    this.canEditOverride,
    required this.rootCauseController,
    required this.actionsTakenController,
    required this.onOpenPartsPicker,
    required this.repairSteps,
    required this.onStepsChanged,
    required this.repairVoiceUrl,
    required this.onRepairVoiceUrlChanged,
    this.diagnosisHeaderSlot,
    this.checklistSlot,
    this.photosSlot,
    this.commentsSlot,
    this.failureCategories = const [],
  });

  void _applyQuickPick(TextEditingController controller, String phrase) {
    final current = controller.text.trim();
    if (current.isEmpty) {
      controller.text = phrase;
    } else if (!current.contains(phrase)) {
      controller.text = '$current؛ $phrase';
    }
    controller.selection = TextSelection.collapsed(
      offset: controller.text.length,
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = CmmsColors.of(context);
    final isAr = context.isArabic;
    final canEdit =
        canEditOverride ??
        (!isCompleted &&
            (workOrder.status == WorkOrderStatus.inProgress ||
                workOrder.status == WorkOrderStatus.pendingParts) &&
            isTech);
    final textStyle = AppText.body(context).copyWith(
      color: colors.ink,
      fontSize: 13.5,
    );
    final rootCauseText = rootCauseController.text.trim();
    final actionsText = actionsTakenController.text.trim();
    final hasRootCause = rootCauseText.isNotEmpty;
    final hasActions = actionsText.isNotEmpty;
    final hasFailureCode =
        workOrder.failureCode != null && workOrder.failureCode!.trim().isNotEmpty;
    final isPreventive = workOrder.type == WorkOrderType.preventive;
    final effectiveRepairVoice = repairVoiceUrl ?? workOrder.repairVoiceUrl;
    final hasAttachments =
        workOrder.voiceNoteUrl != null || effectiveRepairVoice != null;

    var sec = 1;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // 1. Diagnosis — editable for assigned tech; read-only KeyValueRows if
        // populated for others; hidden if empty for non-editors.
        if (canEdit)
          RepairSectionCard(
            number: sec++,
            title: context.tr('repair_sec_diagnosis'),
            isComplete: hasRootCause,
            initiallyExpanded: true,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (diagnosisHeaderSlot != null) ...[
                  diagnosisHeaderSlot!,
                  const SizedBox(height: AppSpace.sm + 4),
                ],
                TextField(
                  key: const Key('cwo_root_cause_field'),
                  controller: rootCauseController,
                  enabled: true,
                  minLines: 1,
                  maxLines: 3,
                  style: textStyle,
                  decoration: InputDecoration(
                    labelText: context.tr('cwo_root_cause'),
                    hintText: context.tr('root_cause_hint'),
                  ),
                ),
                const SizedBox(height: AppSpace.xs + 2),
                Wrap(
                  spacing: AppSpace.xs,
                  runSpacing: AppSpace.xs,
                  children: [
                    for (final phrase in quickPicksForCategories(
                      kRootCauseQuickPicks,
                      failureCategories.isNotEmpty
                          ? failureCategories
                          : workOrder.failureCategories,
                      isAr,
                    ))
                      ActionChip(
                        label: Text(
                          phrase,
                          style: AppText.caption(context)
                              .copyWith(color: colors.ink),
                        ),
                        onPressed: () =>
                            _applyQuickPick(rootCauseController, phrase),
                        visualDensity: VisualDensity.compact,
                        materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      ),
                  ],
                ),
              ],
            ),
          )
        else if (hasFailureCode || hasRootCause)
          RepairSectionCard(
            number: sec++,
            title: context.tr('repair_sec_diagnosis'),
            isComplete: true,
            initiallyExpanded: true,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (hasFailureCode) ...[
                  KeyValueRow(
                    label: context.tr('fc_label'),
                    value: FailureCodesRepository.findDefaultByCode(
                              workOrder.failureCode,
                            )?.label(isAr) ??
                        workOrder.failureCode!,
                    trailing: Text(
                      workOrder.failureCode!,
                      textDirection: TextDirection.ltr,
                      style: AppText.caption(context).copyWith(
                        color: colors.inkMuted,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    showDivider: hasRootCause,
                  ),
                ],
                if (hasRootCause)
                  KeyValueRow(
                    label: context.tr('cwo_root_cause'),
                    value: rootCauseText,
                  ),
              ],
            ),
          ),

        // 2. Actions — editable for assigned tech; read-only if populated for
        // others; hidden if empty for non-editors.
        if (canEdit)
          RepairSectionCard(
            number: sec++,
            title: context.tr('repair_sec_actions'),
            isComplete: hasActions,
            initiallyExpanded: true,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                TextField(
                  key: const Key('cwo_actions_taken_field'),
                  controller: actionsTakenController,
                  enabled: true,
                  minLines: 1,
                  maxLines: 4,
                  style: textStyle,
                  decoration: InputDecoration(
                    labelText: context.tr('cwo_actions_taken'),
                    hintText: context.tr('actions_taken_hint'),
                  ),
                ),
                const SizedBox(height: AppSpace.xs + 2),
                Wrap(
                  spacing: AppSpace.xs,
                  runSpacing: AppSpace.xs,
                  children: [
                    for (final phrase in quickPicksForCategories(
                      kActionsTakenQuickPicks,
                      failureCategories.isNotEmpty
                          ? failureCategories
                          : workOrder.failureCategories,
                      isAr,
                    ))
                      ActionChip(
                        label: Text(
                          phrase,
                          style: AppText.caption(context)
                              .copyWith(color: colors.ink),
                        ),
                        onPressed: () =>
                            _applyQuickPick(actionsTakenController, phrase),
                        visualDensity: VisualDensity.compact,
                        materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      ),
                  ],
                ),
                const SizedBox(height: AppSpace.sm + 4),
                StructuredRepairStepsSection(
                  workOrder: workOrder,
                  isEditable: true,
                  onStepsChanged: onStepsChanged,
                ),
              ],
            ),
          )
        else if (hasActions || repairSteps.isNotEmpty)
          RepairSectionCard(
            number: sec++,
            title: context.tr('repair_sec_actions'),
            isComplete: true,
            initiallyExpanded: true,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (hasActions)
                  KeyValueRow(
                    label: context.tr('cwo_actions_taken'),
                    value: actionsText,
                    showDivider: repairSteps.isNotEmpty,
                  ),
                if (repairSteps.isNotEmpty) ...[
                  if (hasActions) const SizedBox(height: AppSpace.sm),
                  StructuredRepairStepsSection(
                    workOrder: workOrder,
                    isEditable: false,
                    onStepsChanged: onStepsChanged,
                  ),
                ],
              ],
            ),
          ),

        // 3. Spare Parts — always shown for assigned tech; shown read-only for
        // others only when parts were recorded.
        if (canEdit || workOrder.spareParts.isNotEmpty)
          RepairSectionCard(
            number: sec++,
            title: context.tr('repair_sec_parts'),
            isComplete: workOrder.spareParts.isNotEmpty,
            initiallyExpanded: true,
            trailing: StatusChip(
              label: '${workOrder.spareParts.length}',
              bg: colors.info.withValues(alpha: 0.14),
              fg: colors.info,
              icon: Icons.inventory_2_outlined,
              compact: true,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (workOrder.spareParts.isEmpty)
                  Text(
                    context.tr('cwo_no_parts'),
                    style: AppText.caption(context).copyWith(
                      color: colors.inkMuted,
                      fontStyle: FontStyle.italic,
                    ),
                  )
                else
                  Column(
                    children: workOrder.spareParts.map((part) {
                      return Container(
                        margin: const EdgeInsets.only(bottom: AppSpace.sm),
                        padding: const EdgeInsets.symmetric(
                          horizontal: AppSpace.sm + 4,
                          vertical: AppSpace.sm + 2,
                        ),
                        decoration: BoxDecoration(
                          color: colors.surfaceAlt,
                          borderRadius: AppRadius.mdAll,
                          border: Border.all(color: colors.border),
                        ),
                        child: Row(
                          children: [
                            Icon(
                              Icons.settings_suggest_rounded,
                              size: 18,
                              color: colors.brand,
                            ),
                            const SizedBox(width: AppSpace.sm + 2),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    part.name,
                                    style: AppText.label(context).copyWith(
                                      color: colors.ink,
                                      fontSize: 13.5,
                                    ),
                                  ),
                                  if (part.partNumber.isNotEmpty)
                                    Text(
                                      part.partNumber,
                                      textDirection: TextDirection.ltr,
                                      style: AppText.caption(context).copyWith(
                                        color: colors.inkMuted,
                                      ),
                                    ),
                                ],
                              ),
                            ),
                            const SizedBox(width: AppSpace.sm),
                            Directionality(
                              textDirection: TextDirection.ltr,
                              child: StatusChip(
                                label: '× ${part.quantityUsed}',
                                bg: colors.brand.withValues(alpha: 0.14),
                                fg: colors.brand,
                                icon: Icons.tag_rounded,
                                compact: true,
                              ),
                            ),
                          ],
                        ),
                      );
                    }).toList(),
                  ),
                if (canEdit) ...[
                  const SizedBox(height: AppSpace.sm + 4),
                  AppButton.tonal(
                    key: const Key('cwo_open_parts_picker_btn'),
                    label: context.tr('parts_add_btn'),
                    icon: Icons.add_shopping_cart_rounded,
                    expanded: true,
                    onPressed: onOpenPartsPicker,
                  ),
                ],
              ],
            ),
          ),

        // 4. PM Checklist (preventive only)
        if (isPreventive)
          RepairSectionCard(
            number: sec++,
            title: context.tr('repair_sec_checklist'),
            initiallyExpanded: true,
            child: checklistSlot ??
                Text(
                  context.tr('repair_missing_checklist'),
                  style: AppText.caption(context).copyWith(
                    color: colors.inkMuted,
                  ),
                ),
          ),

        // 5. Attachments — viewing stays available to all who can see the WO
        RepairSectionCard(
          number: sec++,
          title: context.tr('repair_sec_attachments'),
          isComplete: hasAttachments,
          initiallyExpanded: hasAttachments || photosSlot != null,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (workOrder.voiceNoteUrl != null) ...[
                VoiceNoteRecorderWidget(
                  label: context.tr('cwo_voice_fault_label'),
                  initialAudioUrl: workOrder.voiceNoteUrl,
                  isEditable: false,
                  bare: true,
                  onAudioUrlChanged: (_) {},
                ),
                const SizedBox(height: AppSpace.sm + 4),
              ],
              if (canEdit || effectiveRepairVoice != null) ...[
                VoiceNoteRecorderWidget(
                  label: context.tr('cwo_voice_repair_label'),
                  workOrderId: workOrder.id,
                  initialAudioUrl: effectiveRepairVoice,
                  isEditable: canEdit,
                  bare: true,
                  onAudioUrlChanged: onRepairVoiceUrlChanged,
                ),
                if (photosSlot != null) const SizedBox(height: AppSpace.sm + 4),
              ],
              if (photosSlot != null) photosSlot!,
            ],
          ),
        ),

        // 6. Comments — available to all who can see the WO
        if (commentsSlot != null)
          RepairSectionCard(
            number: sec++,
            title: context.tr('repair_sec_comments'),
            initiallyExpanded: true,
            child: commentsSlot!,
          ),
      ],
    );
  }
}
