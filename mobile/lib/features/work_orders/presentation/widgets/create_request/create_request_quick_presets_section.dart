import 'package:flutter/material.dart';

import '../../../../../core/design/app_typography.dart';
import '../../../../../core/design/cmms_colors.dart';
import '../../../../../core/design/tokens.dart';
import '../../../../../core/localization/app_strings.dart';

/// Quick fault preset chips for cable plant common breakdowns.
class CreateRequestQuickPresetsSection extends StatelessWidget {
  final List<String> quickFaults;
  final ValueChanged<String> onFaultSelected;

  const CreateRequestQuickPresetsSection({
    super.key,
    required this.quickFaults,
    required this.onFaultSelected,
  });

  @override
  Widget build(BuildContext context) {
    final colors = CmmsColors.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          context.tr('cwo_quick_presets'),
          style: AppText.caption(context).copyWith(
            color: colors.inkMuted,
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: AppSpace.sm),
        Wrap(
          spacing: AppSpace.sm,
          runSpacing: AppSpace.sm,
          children: quickFaults.map((fault) {
            return ActionChip(
              label: Text(
                fault,
                style: AppText.caption(context).copyWith(
                  color: colors.ink,
                  fontWeight: FontWeight.w700,
                ),
              ),
              backgroundColor: colors.surfaceAlt,
              side: BorderSide(color: colors.border),
              onPressed: () => onFaultSelected(fault),
            );
          }).toList(),
        ),
      ],
    );
  }
}
