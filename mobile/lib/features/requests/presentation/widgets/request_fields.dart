import 'package:flutter/material.dart';

import '../../../../core/design/app_typography.dart';
import '../../../../core/design/cmms_colors.dart';
import '../../../../core/design/tokens.dart';
import '../../../../core/localization/app_strings.dart';
import '../../../../core/utils/digits.dart';
import '../../domain/models/request_models.dart';

IconData requestIcon(String name) => switch (name) {
      'hammer' => Icons.hardware_rounded,
      'truck' => Icons.local_shipping_rounded,
      'snowflake' || 'air' => Icons.ac_unit_rounded,
      'wrench' => Icons.build_rounded,
      _ => Icons.assignment_rounded,
    };

/// The questions a kind of request asks, as the admin wrote them.
class RequestFieldInputs extends StatelessWidget {
  final List<RequestField> fields;
  final Map<String, String> values;
  final void Function(String key, String value) onChanged;
  const RequestFieldInputs({super.key, required this.fields, required this.values, required this.onChanged});

  Future<void> _pickDate(BuildContext context, RequestField f) async {
    final now = DateTime.now();
    final day = await showDatePicker(
      context: context,
      initialDate: DateTime.tryParse(values[f.key] ?? '') ?? now,
      firstDate: DateTime(now.year - 1),
      lastDate: DateTime(now.year + 3),
    );
    if (day != null) onChanged(f.key, day.toIso8601String().substring(0, 10));
  }

  @override
  Widget build(BuildContext context) {
    final isAr = context.isArabic;
    // Short answers sit two to a line; lists and long text take the whole line.
    final lines = <List<RequestField>>[];
    bool short(RequestField f) => f.type != 'choice' && f.type != 'long';
    for (final f in fields) {
      if (short(f) && lines.isNotEmpty && lines.last.length == 1 && short(lines.last.first)) {
        lines.last.add(f);
      } else {
        lines.add([f]);
      }
    }
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      for (final line in lines)
        Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
          for (final f in line) ...[
            if (f != line.first) const SizedBox(width: AppSpace.xs),
            Expanded(child: _field(context, f, isAr)),
          ],
        ]),
    ]);
  }

  Widget _field(BuildContext context, RequestField f, bool isAr) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: AppSpace.sm, bottom: AppSpace.xxs),
            child: Text.rich(TextSpan(children: [
              TextSpan(text: f.label(isAr), style: AppText.label(context)),
              if (f.required) TextSpan(text: ' *', style: AppText.label(context, color: CmmsColors.of(context).danger)),
            ])),
          ),
          if (f.type == 'choice')
            Wrap(spacing: AppSpace.xs, runSpacing: AppSpace.xxs, children: [
              for (final o in f.options)
                ChoiceChip(
                  key: Key('field_${f.key}_$o'),
                  label: Text(o),
                  showCheckmark: false,
                  selected: values[f.key] == o,
                  onSelected: (_) => onChanged(f.key, o),
                ),
            ])
          else if (f.type == 'date')
            TextFormField(
              key: ValueKey('${f.key}_${values[f.key]}'),
              initialValue: values[f.key],
              readOnly: true,
              onTap: () => _pickDate(context, f),
              decoration: InputDecoration(
                hintText: isAr ? 'اختار اليوم' : 'Choose a day',
                suffixIcon: const Icon(Icons.event_rounded, size: AppIconSize.md),
              ),
            )
          else
            TextFormField(
              key: Key('field_${f.key}'),
              initialValue: values[f.key],
              minLines: f.type == 'long' ? 2 : 1,
              maxLines: f.type == 'long' ? 4 : 1,
              keyboardType: f.type == 'number' ? const TextInputType.numberWithOptions(decimal: true) : null,
              onChanged: (v) => onChanged(f.key, f.type == 'number' ? normalizeDigits(v).replaceAll(',', '.') : v),
            ),
        ],
      );
}

/// The first required question without an answer.
RequestField? firstUnanswered(List<RequestField> fields, Map<String, String> values) {
  for (final f in fields) {
    if (f.required && (values[f.key] ?? '').trim().isEmpty) return f;
  }
  return null;
}
