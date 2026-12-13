import 'package:flutter/material.dart';

import '../../../../../core/design/app_typography.dart';
import '../../../../../core/design/cmms_colors.dart';
import '../../../../../core/design/status_styles.dart';
import '../../../../../core/design/tokens.dart';
import '../../../../../core/localization/app_strings.dart';
import '../../../domain/enums/priority.dart';
import '../../../domain/enums/work_order_type.dart';

/// Request type and priority chip selectors for a new work order.
class CreateRequestTypePrioritySection extends StatelessWidget {
  final WorkOrderType selectedType;
  final ValueChanged<WorkOrderType> onTypeChanged;
  final Priority selectedPriority;
  final ValueChanged<Priority> onPriorityChanged;

  const CreateRequestTypePrioritySection({
    super.key,
    required this.selectedType,
    required this.onTypeChanged,
    required this.selectedPriority,
    required this.onPriorityChanged,
  });

  Color _typeColor(CmmsColors colors, WorkOrderType t) {
    switch (t) {
      case WorkOrderType.breakdown:
        return colors.danger;
      case WorkOrderType.preventive:
        return colors.brand;
      case WorkOrderType.corrective:
        return colors.warning;
      case WorkOrderType.inspection:
        return colors.info;
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = CmmsColors.of(context);
    final brightness = Theme.of(context).brightness;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _label(context, colors, context.tr('request_type_label')),
        const SizedBox(height: AppSpace.sm),
        DropdownButtonFormField<WorkOrderType>(
          key: const Key('create_request_type_dropdown'),
          initialValue: selectedType,
          isExpanded: true,
          decoration: const InputDecoration(isDense: true),
          items: WorkOrderType.values.map((t) {
            final c = _typeColor(colors, t);
            return DropdownMenuItem<WorkOrderType>(
              value: t,
              child: Row(
                children: [
                  Container(
                    width: 8,
                    height: 8,
                    decoration: BoxDecoration(color: c, shape: BoxShape.circle),
                  ),
                  const SizedBox(width: AppSpace.sm),
                  Text(
                    t.localizedName(context.isArabic),
                    style: AppText.body(context),
                  ),
                ],
              ),
            );
          }).toList(),
          onChanged: (v) {
            if (v != null) onTypeChanged(v);
          },
        ),
        const SizedBox(height: AppSpace.md),
        _label(context, colors, context.tr('severity_priority_label')),
        const SizedBox(height: AppSpace.sm),
        DropdownButtonFormField<Priority>(
          key: const Key('create_request_priority_dropdown'),
          initialValue: selectedPriority,
          isExpanded: true,
          decoration: const InputDecoration(isDense: true),
          items: Priority.values.reversed.map((p) {
            final pStyle = PriorityStyle.of(p, brightness: brightness);
            return DropdownMenuItem<Priority>(
              value: p,
              child: Row(
                children: [
                  Container(
                    width: 8,
                    height: 8,
                    decoration: BoxDecoration(
                      color: pStyle.fg,
                      shape: BoxShape.circle,
                    ),
                  ),
                  const SizedBox(width: AppSpace.sm),
                  Text(
                    context.tr(pStyle.labelKey),
                    style: AppText.body(context),
                  ),
                ],
              ),
            );
          }).toList(),
          onChanged: (v) {
            if (v != null) onPriorityChanged(v);
          },
        ),
      ],
    );
  }

  Widget _label(BuildContext context, CmmsColors colors, String text) => Text(
        text,
        style: AppText.caption(context).copyWith(
          color: colors.inkMuted,
          fontWeight: FontWeight.w700,
        ),
      );
}
