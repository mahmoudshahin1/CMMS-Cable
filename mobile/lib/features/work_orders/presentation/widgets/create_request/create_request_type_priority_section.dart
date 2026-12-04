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
        Wrap(
          spacing: AppSpace.sm,
          runSpacing: AppSpace.sm,
          children: WorkOrderType.values.map((t) {
            final c = _typeColor(colors, t);
            return _SelectableChip(
              label: t.localizedName(context.isArabic),
              color: c,
              selected: selectedType == t,
              onTap: () => onTypeChanged(t),
            );
          }).toList(),
        ),
        const SizedBox(height: AppSpace.md),
        _label(context, colors, context.tr('severity_priority_label')),
        const SizedBox(height: AppSpace.sm),
        Wrap(
          spacing: AppSpace.sm,
          runSpacing: AppSpace.sm,
          children: Priority.values.reversed.map((p) {
            final pStyle = PriorityStyle.of(p, brightness: brightness);
            return _SelectableChip(
              label: context.tr(pStyle.labelKey),
              color: pStyle.fg,
              selected: selectedPriority == p,
              onTap: () => onPriorityChanged(p),
            );
          }).toList(),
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

class _SelectableChip extends StatelessWidget {
  final String label;
  final Color color;
  final bool selected;
  final VoidCallback onTap;

  const _SelectableChip({
    required this.label,
    required this.color,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final colors = CmmsColors.of(context);
    return ChoiceChip(
      label: Text(label),
      selected: selected,
      onSelected: (_) => onTap(),
      selectedColor: color.withValues(alpha: 0.16),
      backgroundColor: colors.surfaceAlt,
      side: BorderSide(color: selected ? color : colors.border),
      labelStyle: AppText.label(context).copyWith(
        color: selected ? color : colors.ink,
      ),
      showCheckmark: false,
    );
  }
}
