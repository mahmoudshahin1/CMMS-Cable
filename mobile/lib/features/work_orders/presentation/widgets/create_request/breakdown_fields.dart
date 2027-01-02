import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:uuid/uuid.dart';

import '../../../../../core/config/app_config.dart';
import '../../../../../core/design/app_typography.dart';
import '../../../../../core/design/cmms_colors.dart';
import '../../../../../core/design/components/components.dart';
import '../../../../../core/design/tokens.dart';
import '../../../../../core/localization/app_strings.dart';
import '../../../../assets/domain/models/machine_model.dart';
import '../../../domain/enums/work_order_status.dart';
import '../../../domain/enums/work_order_type.dart';
import '../../../domain/models/failure_category.dart';
import '../../../domain/models/work_order_model.dart';
import '../../cubit/work_order_cubit.dart';
import '../../cubit/work_order_state.dart';
import '../../screens/work_order_detail_screen.dart';
import '../photos/photo_picker_row.dart';
import '../voice_note_recorder_widget.dart';
import '../wo_visuals.dart';

/// Used until the admin's own list arrives, by localization key.
const _builtInFaults = [
  ('mechanical', 'cwo_qf_wire_break'),
  ('mechanical', 'cwo_qf_belt_slip'),
  ('mechanical', 'cwo_qf_pressure_drop'),
  ('mechanical', 'cwo_qf_dancer_limit'),
  ('mechanical', 'cwo_qf_traverse_jam'),
  ('mechanical', 'cwo_qf_pump_trip'),
  ('electrical', 'cwo_qf_motor_overload'),
  ('electrical', 'cwo_qf_heater_high'),
  ('electrical', 'cwo_qf_spark_arc'),
];

/// The common faults that fit [type]; all of them before a choice.
List<String> commonFaults(BuildContext context, String? type) {
  bool fits(String kind) => type != 'mechanical' && type != 'electrical' || kind == type;
  final own = AppConfig.instance.commonFaults;
  if (own.isNotEmpty) return [for (final f in own) if (fits(f.kind)) f.label(context.isArabic)];
  return [for (final (kind, key) in _builtInFaults) if (fits(kind)) context.tr(key)];
}

/// "DR03: motor overload", or the type alone when nothing was written.
String breakdownTitle(MachineModel machine, String type, String fault, bool isArabic) =>
    '${machine.code}: ${fault.trim().isEmpty ? kBreakdownTypes.firstWhere((o) => o.code == type).label(isArabic) : fault.trim()}';

/// Mechanical or electrical: the one thing every breakdown report needs.
class BreakdownTypePicker extends StatelessWidget {
  final String? value;
  final bool hasError;
  final ValueChanged<String>? onChanged;
  const BreakdownTypePicker({super.key, required this.value, this.hasError = false, required this.onChanged});

  @override
  Widget build(BuildContext context) {
    final isAr = context.isArabic;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      SectionHeader(title: isAr ? 'إيه نوع العطل؟' : 'What kind of breakdown?'),
      const SizedBox(height: AppSpace.xs),
      IntrinsicHeight(
        child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          for (final (code, icon, label) in [
            ('mechanical', Icons.settings_rounded, isAr ? 'ميكانيكا' : 'Mechanical'),
            ('electrical', Icons.bolt_rounded, isAr ? 'كهرباء' : 'Electrical'),
          ]) ...[
            if (code != 'mechanical') const SizedBox(width: AppSpace.xs),
            Expanded(
              child: ChoiceTile(
                key: Key('simple_type_$code'),
                icon: icon,
                label: label,
                selected: value == code,
                hasError: hasError,
                onTap: onChanged == null ? null : () => onChanged!(code),
              ),
            ),
          ],
        ]),
      ),
      if (hasError)
        Padding(
          padding: const EdgeInsets.only(top: AppSpace.xxs),
          child: Text(
            isAr ? 'اختار نوع العطل' : 'Choose the breakdown type',
            style: AppText.caption(context, color: CmmsColors.of(context).danger),
          ),
        ),
    ]);
  }
}

/// What happened: write it, or pick it from the short list behind one button.
class FaultField extends StatelessWidget {
  final TextEditingController controller;

  /// The chosen breakdown type; the list only offers faults of that type.
  final String? type;
  final bool enabled;
  final FormFieldValidator<String>? validator;
  const FaultField({super.key, required this.controller, required this.type, this.enabled = true, this.validator});

  Future<void> _pickCommon(BuildContext context) async {
    final picked = await showAppSheet<String>(
      context,
      title: context.isArabic ? 'أعطال شائعة' : 'Common faults',
      body: (sheet) => Column(mainAxisSize: MainAxisSize.min, children: [
        for (final fault in commonFaults(sheet, type))
          ListTile(
            key: Key('fault_$fault'),
            dense: true,
            contentPadding: EdgeInsets.zero,
            title: Text(fault, style: AppText.body(sheet)),
            onTap: () => Navigator.of(sheet).pop(fault),
          ),
      ]),
    );
    if (picked != null) controller.text = picked;
  }

  @override
  Widget build(BuildContext context) {
    final isAr = context.isArabic;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      SectionHeader(
        title: validator == null ? (isAr ? 'إيه اللي حصل؟ (اختياري)' : 'What happened? (optional)') : (isAr ? 'المطلوب' : 'What is needed'),
        trailing: validator == null
            ? TextButton.icon(
                key: const Key('common_faults_btn'),
                onPressed: enabled ? () => _pickCommon(context) : null,
                icon: const Icon(Icons.list_rounded, size: AppIconSize.sm),
                label: Text(isAr ? 'أعطال شائعة' : 'Common faults'),
              )
            : null,
      ),
      TextFormField(
        key: const Key('simple_breakdown_reason'),
        controller: controller,
        enabled: enabled,
        minLines: 1,
        maxLines: 3,
        validator: validator,
        decoration: InputDecoration(
          hintText: isAr ? 'اكتب باختصار، أو اختار من الأعطال الشائعة' : 'A few words, or pick a common fault',
        ),
      ),
    ]);
  }
}

/// Photo and voice, both optional.
class EvidenceFields extends StatelessWidget {
  final String workOrderId;
  final List<PendingPhotoItem> photos;
  final bool enabled;
  final ValueChanged<List<PendingPhotoItem>> onPhotosChanged;
  final ValueChanged<String?> onVoiceChanged;

  /// A recording is going on: sent now, the report would go without it.
  final ValueChanged<bool> onRecording;
  const EvidenceFields({
    super.key,
    required this.workOrderId,
    required this.photos,
    this.enabled = true,
    required this.onPhotosChanged,
    required this.onVoiceChanged,
    required this.onRecording,
  });

  @override
  Widget build(BuildContext context) {
    final isAr = context.isArabic;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      SectionHeader(title: isAr ? 'صورة وصوت (اختياري)' : 'Photo and voice (optional)'),
      const SizedBox(height: AppSpace.xs),
      AppCard(
        padding: const EdgeInsets.all(AppSpace.sm),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          PhotoPickerRow(
            photos: photos,
            editable: enabled,
            onPhotoAdded: (path) =>
                onPhotosChanged([...photos, PendingPhotoItem(id: const Uuid().v4(), localPath: path)]),
            onRemove: (i) => onPhotosChanged([...photos]..removeAt(i)),
          ),
          Divider(height: AppSpace.md, color: CmmsColors.of(context).border),
          VoiceNoteRecorderWidget(
            label: isAr ? 'تسجيل صوت' : 'Record voice',
            workOrderId: workOrderId,
            isEditable: enabled,
            bare: true,
            onBusyChanged: onRecording,
            onAudioUrlChanged: onVoiceChanged,
          ),
        ]),
      ),
    ]);
  }
}

/// The machine's breakdowns that are still open, so nobody reports one twice.
class OpenBreakdownsNotice extends StatelessWidget {
  final String machineId;
  const OpenBreakdownsNotice({super.key, required this.machineId});

  @override
  Widget build(BuildContext context) {
    final isAr = context.isArabic;
    final colors = CmmsColors.of(context);
    final state = context.watch<WorkOrderCubit>().state;
    final List<WorkOrderModel> open = state is WorkOrderLoaded
        ? state.allWorkOrders
            .where((w) => w.machineId == machineId && w.type == WorkOrderType.breakdown && w.status.isActive)
            .toList()
        : const [];
    if (open.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpace.sm),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        SectionHeader(title: isAr ? 'متبلّغ عنها قبل كده' : 'Already reported', count: open.length),
        const SizedBox(height: AppSpace.xs),
        for (final wo in open)
          Padding(
            padding: const EdgeInsets.only(bottom: AppSpace.xs),
            child: RecordRow(
              icon: isoForWorkOrder(wo),
              title: wo.title,
              titleMaxLines: 1,
              accentColor: colors.danger,
              badges: [StatusChip.workOrder(context, wo.status, compact: true)],
              meta: woAgeText(context, wo.createdAt),
              onTap: () => Navigator.of(context)
                  .push(MaterialPageRoute(builder: (_) => WorkOrderDetailScreen(workOrder: wo))),
            ),
          ),
        Text(
          isAr ? 'عطل تاني غير ده؟ كمّل تحت.' : 'A different one? Continue below.',
          style: AppText.caption(context, color: colors.inkMuted),
        ),
      ]),
    );
  }
}
