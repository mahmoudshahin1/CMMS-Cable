import 'package:flutter/material.dart';

import '../../../../../core/auth/people_names.dart';
import '../../../../../core/design/cmms_colors.dart';
import '../../../../../core/localization/app_strings.dart';
import '../../../domain/models/work_order_activity_log.dart';
import 'timeline_details_table.dart';
import 'timeline_people.dart';
import 'timeline_shift_badge.dart';
import 'timeline_step_helper.dart';

/// One step of the history: what happened, who did it, what they wrote and when.
class TimelineLogContentBox extends StatelessWidget {
  final WorkOrderActivityLog log;
  final TimelinePeople people;

  const TimelineLogContentBox({super.key, required this.log, this.people = const TimelinePeople()});

  /// What a person wrote with the step.
  String? get _note {
    for (final key in const ['summary', 'reason', 'note', 'comments', 'notes']) {
      final text = '${log.details?[key] ?? ''}'.trim();
      if (text.isNotEmpty) return text;
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final colors = CmmsColors.of(context);
    final isAr = context.isArabic;
    final stepColor = TimelineStepHelper.getStepColor(log.stepName);
    final actor = people.actorOf(log, isArabic: isAr);
    final role = roleCodeLabel(actor.role, isAr);
    final roleColor = TimelineStepHelper.getRoleBadgeColor(actor.role);
    final note = _note;

    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: colors.bg,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: stepColor.withValues(alpha: 0.3)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  TimelineStepHelper.getLocalizedStepTitle(context, log.stepName),
                  style: TextStyle(color: stepColor, fontWeight: FontWeight.bold, fontSize: 13),
                ),
              ),
              if (role.isNotEmpty)
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(
                    color: roleColor.withValues(alpha: 0.15),
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Text(
                    role,
                    style: TextStyle(color: roleColor, fontSize: 10.5, fontWeight: FontWeight.bold),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 6),
          Row(
            children: [
              Icon(Icons.person_rounded, size: 13, color: colors.inkMuted),
              const SizedBox(width: 4),
              Expanded(
                child: Text(
                  actor.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: colors.ink, fontSize: 12, fontWeight: FontWeight.w600),
                ),
              ),
            ],
          ),
          if (note != null) ...[
            const SizedBox(height: 6),
            Text(note, style: TextStyle(color: colors.ink, fontSize: 12.5, height: 1.3)),
          ],
          TimelineDetailsTable(details: log.details, people: people),
          const SizedBox(height: 8),
          TimelineShiftBadge(chronology: log.effectiveChronology),
        ],
      ),
    );
  }
}
