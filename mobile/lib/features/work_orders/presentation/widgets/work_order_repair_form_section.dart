import 'package:flutter/material.dart';

import '../../../../core/localization/app_strings.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/c_palette.dart';
import '../../../../core/widgets/c_kit.dart';
import '../../domain/enums/work_order_status.dart';
import '../../domain/enums/work_order_type.dart';
import '../../domain/models/repair_step_model.dart';
import '../../domain/models/work_order_model.dart';
import 'repair/repair_section_card.dart';
import 'structured_repair_steps_section.dart';
import 'voice_note_recorder_widget.dart';

/// Renders the redesigned numbered repair sections:
/// 1 Diagnosis, 2 Actions, 3 Spare Parts, 4 PM Checklist (preventive only),
/// 5 Attachments, 6 Comments.
class WorkOrderRepairFormSection extends StatelessWidget {
  final WorkOrderModel workOrder;
  final bool isCompleted;
  final bool isTech;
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

  const WorkOrderRepairFormSection({
    super.key,
    required this.workOrder,
    required this.isCompleted,
    required this.isTech,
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
  });

  @override
  Widget build(BuildContext context) {
    final canEdit =
        !isCompleted &&
        (workOrder.status == WorkOrderStatus.inProgress ||
            workOrder.status == WorkOrderStatus.pendingParts) &&
        isTech;
    final textStyle = TextStyle(color: cTitleColor(context), fontSize: 13.5);
    final hasRootCause = rootCauseController.text.trim().isNotEmpty;
    final hasActions = actionsTakenController.text.trim().isNotEmpty;
    final isPreventive = workOrder.type == WorkOrderType.preventive;
    final hasAttachments =
        workOrder.voiceNoteUrl != null ||
        (repairVoiceUrl ?? workOrder.repairVoiceUrl) != null;

    var sec = 1;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // 1. Diagnosis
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
                const SizedBox(height: 12),
              ],
              TextField(
                key: const Key('cwo_root_cause_field'),
                controller: rootCauseController,
                enabled: canEdit,
                minLines: 1,
                maxLines: 3,
                style: textStyle,
                decoration: cInputDecoration(
                  context,
                  label: context.tr('cwo_root_cause'),
                  hint: context.tr('root_cause_hint'),
                ),
              ),
            ],
          ),
        ),

        // 2. Actions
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
                enabled: canEdit,
                minLines: 1,
                maxLines: 4,
                style: textStyle,
                decoration: cInputDecoration(
                  context,
                  label: context.tr('cwo_actions_taken'),
                  hint: context.tr('actions_taken_hint'),
                ),
              ),
              const SizedBox(height: 12),
              StructuredRepairStepsSection(
                workOrder: workOrder,
                isEditable: canEdit,
                onStepsChanged: onStepsChanged,
              ),
            ],
          ),
        ),

        // 3. Spare Parts
        RepairSectionCard(
          number: sec++,
          title: context.tr('repair_sec_parts'),
          isComplete: workOrder.spareParts.isNotEmpty,
          initiallyExpanded: true,
          trailing: CStatusPill(
            label: '${workOrder.spareParts.length}',
            color: CPalette.sky,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (workOrder.spareParts.isEmpty)
                Text(
                  context.tr('cwo_no_parts'),
                  style: TextStyle(
                    color: cMutedColor(context),
                    fontSize: 12.5,
                    fontStyle: FontStyle.italic,
                  ),
                )
              else
                Column(
                  children: workOrder.spareParts.map((part) {
                    return Container(
                      margin: const EdgeInsets.only(bottom: 8),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 10,
                      ),
                      decoration: BoxDecoration(
                        color: cFieldColor(context),
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: Row(
                        children: [
                          Icon(
                            Icons.settings_suggest_rounded,
                            size: 18,
                            color: context.isDarkMode
                                ? CPalette.sky
                                : CPalette.blue,
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  part.name,
                                  style: TextStyle(
                                    color: cTitleColor(context),
                                    fontSize: 13.5,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                                if (part.partNumber.isNotEmpty)
                                  Text(
                                    part.partNumber,
                                    textDirection: TextDirection.ltr,
                                    style: TextStyle(
                                      color: cMutedColor(context),
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 8),
                          Directionality(
                            textDirection: TextDirection.ltr,
                            child: CStatusPill(
                              label: '× ${part.quantityUsed}',
                              color: context.isDarkMode
                                  ? CPalette.sky
                                  : CPalette.blue,
                            ),
                          ),
                        ],
                      ),
                    );
                  }).toList(),
                ),
              if (canEdit) ...[
                const SizedBox(height: 12),
                CSoftButton(
                  key: const Key('cwo_open_parts_picker_btn'),
                  label: context.tr('parts_add_btn'),
                  icon: Icons.add_shopping_cart_rounded,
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
                  style: TextStyle(
                    color: cMutedColor(context),
                    fontSize: 12.5,
                  ),
                ),
          ),

        // 5. Attachments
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
                const SizedBox(height: 12),
              ],
              VoiceNoteRecorderWidget(
                label: context.tr('cwo_voice_repair_label'),
                workOrderId: workOrder.id,
                initialAudioUrl: repairVoiceUrl ?? workOrder.repairVoiceUrl,
                isEditable: canEdit,
                bare: true,
                onAudioUrlChanged: onRepairVoiceUrlChanged,
              ),
              if (photosSlot != null) ...[
                const SizedBox(height: 12),
                photosSlot!,
              ],
            ],
          ),
        ),

        // 6. Comments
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
