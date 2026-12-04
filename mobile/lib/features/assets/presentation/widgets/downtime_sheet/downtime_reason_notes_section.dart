import 'package:flutter/material.dart';

import '../../../../../core/design/app_typography.dart';
import '../../../../../core/design/cmms_colors.dart';
import '../../../../../core/design/tokens.dart';
import '../../../../../core/localization/app_strings.dart';
import 'downtime_choice_pill.dart';

/// Quick reason chips and description field for the downtime sheet.
class DowntimeReasonNotesSection extends StatelessWidget {
  final TextEditingController reasonController;
  final List<String> quickReasons;
  final ValueChanged<String> onQuickReasonSelected;

  const DowntimeReasonNotesSection({
    super.key,
    required this.reasonController,
    required this.quickReasons,
    required this.onQuickReasonSelected,
  });

  @override
  Widget build(BuildContext context) {
    final colors = CmmsColors.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          context.tr('ds_quick_reasons'),
          style: AppText.label(context).copyWith(color: colors.ink),
        ),
        const SizedBox(height: AppSpace.sm),
        ValueListenableBuilder<TextEditingValue>(
          valueListenable: reasonController,
          builder: (context, value, _) {
            return Wrap(
              spacing: AppSpace.sm,
              runSpacing: AppSpace.sm,
              children: quickReasons.map((reason) {
                return DowntimeChoicePill(
                  label: reason,
                  selected: value.text == reason,
                  onTap: () => onQuickReasonSelected(reason),
                );
              }).toList(),
            );
          },
        ),
        const SizedBox(height: AppSpace.sm + 4),
        TextField(
          controller: reasonController,
          minLines: 2,
          maxLines: 3,
          style: AppText.body(context).copyWith(color: colors.ink),
          decoration: InputDecoration(
            hintText: context.tr('ds_desc_hint'),
          ),
        ),
      ],
    );
  }
}
