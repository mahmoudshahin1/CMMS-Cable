import 'package:flutter/material.dart';

import '../../../../../core/design/app_typography.dart';
import '../../../../../core/design/cmms_colors.dart';
import '../../../../../core/design/tokens.dart';

/// Standard selection chip for downtime categories and quick-reason presets.
class DowntimeChoicePill extends StatelessWidget {
  final String label;
  final bool selected;
  final VoidCallback onTap;

  const DowntimeChoicePill({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final colors = CmmsColors.of(context);
    return ChoiceChip(
      label: Text(
        label,
        style: AppText.label(context).copyWith(
          color: selected ? colors.onBrand : colors.ink,
        ),
      ),
      selected: selected,
      onSelected: (_) => onTap(),
      showCheckmark: false,
      selectedColor: colors.brand,
      backgroundColor: colors.surfaceAlt,
      side: BorderSide(
        color: selected ? colors.brand : colors.border,
      ),
      shape: RoundedRectangleBorder(borderRadius: AppRadius.pillAll),
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpace.sm + 2,
        vertical: AppSpace.xs + 2,
      ),
      materialTapTargetSize: MaterialTapTargetSize.padded,
    );
  }
}
