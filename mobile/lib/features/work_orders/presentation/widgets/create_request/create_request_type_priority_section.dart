import 'package:flutter/material.dart';

import '../../../../../core/localization/app_strings.dart';
import '../../../../../core/theme/app_colors.dart';
import '../../../../../core/theme/c_palette.dart';
import '../../../../../core/widgets/c_kit.dart';
import '../../../domain/enums/priority.dart';
import '../../../domain/enums/work_order_type.dart';
import '../wo_visuals.dart';

/// Request type and priority pill selectors for a new work order
/// (breakdown = red, high priority = orange, ...). Rendered without its own
/// card so the screen can group it with the quick presets.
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

  Color _typeColor(WorkOrderType t) {
    switch (t) {
      case WorkOrderType.breakdown:
        return CPalette.critical;
      case WorkOrderType.preventive:
        return CPalette.blue;
      case WorkOrderType.corrective:
        return CPalette.assigned;
      case WorkOrderType.inspection:
        return CPalette.sky;
    }
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        CSectionTitle(context.tr('cwo_type_priority_title')),
        const SizedBox(height: 14),
        _label(context, context.tr('request_type_label')),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: WorkOrderType.values.map((t) {
            return _Pill(
              label: t.localizedName(context.isArabic),
              color: _typeColor(t),
              selected: selectedType == t,
              onTap: () => onTypeChanged(t),
            );
          }).toList(),
        ),
        const SizedBox(height: 14),
        _label(context, context.tr('severity_priority_label')),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: Priority.values.reversed.map((p) {
            return _Pill(
              label: woPriorityLabel(context, p),
              color: woPriorityColor(p),
              selected: selectedPriority == p,
              onTap: () => onPriorityChanged(p),
            );
          }).toList(),
        ),
      ],
    );
  }

  Widget _label(BuildContext context, String text) => Text(
    text,
    style: TextStyle(
      color: cMutedColor(context),
      fontSize: 12,
      fontWeight: FontWeight.w700,
    ),
  );
}

class _Pill extends StatelessWidget {
  final String label;
  final Color color;
  final bool selected;
  final VoidCallback onTap;

  const _Pill({
    required this.label,
    required this.color,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final dark = context.isDarkMode;
    return Material(
      color: selected ? color : cFieldColor(context),
      borderRadius: BorderRadius.circular(30),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: selected
                  ? Colors.white
                  : (dark ? AppColors.textSecondary : CPalette.textMuted),
              fontSize: 13.5,
              fontWeight: FontWeight.w800,
            ),
          ),
        ),
      ),
    );
  }
}
