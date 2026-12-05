import 'package:flutter/material.dart';
import '../../../../core/design/cmms_colors.dart';
import '../../../../core/localization/app_strings.dart';
import '../../../../core/widgets/c_kit.dart';
import '../../domain/models/repair_step_model.dart';

/// Renders a single row representing a recorded repair step.
class RepairStepItemTile extends StatelessWidget {
  final int index;
  final RepairStepModel step;
  final bool isEditable;
  final VoidCallback? onRemove;

  const RepairStepItemTile({
    super.key,
    required this.index,
    required this.step,
    required this.isEditable,
    this.onRemove,
  });

  @override
  Widget build(BuildContext context) {
    final accent = (Theme.of(context).brightness == Brightness.dark) ? CmmsColors.of(context).brand : CmmsColors.of(context).brand;
    final qty = step.quantity != null ? ' (×${step.quantity})' : '';
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: cFieldColor(context),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Row(
        children: [
          CircleAvatar(
            radius: 12,
            backgroundColor: CmmsColors.of(context).brand.withValues(alpha: 0.2),
            child: Text(
              '${index + 1}',
              style: TextStyle(
                color: accent,
                fontSize: 11.5,
                fontWeight: FontWeight.w900,
              ),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  step.description,
                  style: TextStyle(
                    color: cTitleColor(context),
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                if (step.partName != null) ...[
                  const SizedBox(height: 2),
                  Text(
                    '${context.tr('cwo_part_prefix')} ${step.partName}$qty',
                    style: TextStyle(color: accent, fontSize: 11.5),
                  ),
                ],
              ],
            ),
          ),
          if (isEditable && onRemove != null)
            IconButton(
              icon: const Icon(Icons.close_rounded, size: 18),
              color: CmmsColors.of(context).danger,
              padding: EdgeInsets.zero,
              constraints: const BoxConstraints(),
              onPressed: onRemove,
            ),
        ],
      ),
    );
  }
}
