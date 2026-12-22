import 'package:flutter/material.dart';

import '../../../../../core/design/cmms_colors.dart';
import '../../../../../core/localization/app_strings.dart';
import 'timeline_people.dart';
import 'timeline_step_helper.dart';

/// The facts of one step in words; what only the system needs stays out.
class TimelineDetailsTable extends StatelessWidget {
  final Map<String, dynamic>? details;
  final TimelinePeople people;

  const TimelineDetailsTable({super.key, required this.details, this.people = const TimelinePeople()});

  static const _people = {
    'technician', 'technicianId', 'technician_id', 'assignee_id', 'supervisor', 'supervisorId', 'supervisor_id',
  };

  @override
  Widget build(BuildContext context) {
    final colors = CmmsColors.of(context);
    final raw = details ?? const <String, dynamic>{};
    final rows = <String, String>{};
    // Names come before ids, so an id never replaces the name next to it.
    final keys = raw.keys.toList()
      ..sort((a, b) => (a.toLowerCase().endsWith('id') ? 1 : 0) - (b.toLowerCase().endsWith('id') ? 1 : 0));
    for (final key in keys) {
      final label = TimelineStepHelper.detailLabel(context, key);
      final value = '${raw[key] ?? ''}'.trim();
      if (label == null || value.isEmpty || rows.containsKey(label)) continue;
      rows[label] = _people.contains(key)
          ? people.nameOf(value, isArabic: context.isArabic)
          : TimelineStepHelper.detailValue(context, value);
    }
    if (rows.isEmpty) return const SizedBox.shrink();

    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(top: 8),
      padding: const EdgeInsets.all(8),
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: colors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final row in rows.entries)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 2),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '${row.key}: ',
                    style: TextStyle(color: colors.inkMuted, fontSize: 11, fontWeight: FontWeight.w600),
                  ),
                  Expanded(child: Text(row.value, style: TextStyle(color: colors.ink, fontSize: 11))),
                ],
              ),
            ),
        ],
      ),
    );
  }
}
