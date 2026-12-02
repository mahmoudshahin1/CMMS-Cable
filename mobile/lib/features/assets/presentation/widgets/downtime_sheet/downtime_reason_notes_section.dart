import 'package:flutter/material.dart';

import '../../../../../core/localization/app_strings.dart';
import '../../../../../core/widgets/c_kit.dart';
import 'downtime_choice_pill.dart';

/// Quick reason chips and the soft description field for the downtime sheet.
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
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          context.tr('ds_quick_reasons'),
          style: TextStyle(
            color: cTitleColor(context),
            fontSize: 14,
            fontWeight: FontWeight.w900,
          ),
        ),
        const SizedBox(height: 10),
        ValueListenableBuilder<TextEditingValue>(
          valueListenable: reasonController,
          builder: (context, value, _) {
            return Wrap(
              spacing: 8,
              runSpacing: 8,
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
        const SizedBox(height: 14),
        TextField(
          controller: reasonController,
          minLines: 2,
          maxLines: 3,
          style: TextStyle(color: cTitleColor(context), fontSize: 14),
          decoration: cInputDecoration(
            context,
            hint: context.tr('ds_desc_hint'),
          ),
        ),
      ],
    );
  }
}
