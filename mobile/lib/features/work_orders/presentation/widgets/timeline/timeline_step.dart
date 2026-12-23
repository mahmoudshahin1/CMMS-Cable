import 'package:flutter/material.dart';

import '../../../../../core/auth/people_names.dart';
import '../../../../../core/design/app_typography.dart';
import '../../../../../core/design/cmms_colors.dart';
import '../../../../../core/design/tokens.dart';
import '../../../../../core/localization/app_strings.dart';
import '../../../domain/models/work_order_activity_log.dart';
import 'timeline_people.dart';
import 'timeline_step_helper.dart';

/// One step of the history: what happened and when, who did it, and what they wrote.
class TimelineStep extends StatelessWidget {
  final WorkOrderActivityLog log;
  final TimelinePeople people;

  /// How long after the step before it.
  final Duration? after;
  final bool isLast;

  const TimelineStep({super.key, required this.log, this.people = const TimelinePeople(), this.after, this.isLast = false});

  static const _notes = ['summary', 'reason', 'note', 'comments', 'notes'];
  static const _people = {
    'technician', 'technicianId', 'technician_id', 'assignee_id', 'supervisor', 'supervisorId', 'supervisor_id',
  };

  /// The facts in words; what only the system needs stays out.
  Map<String, String> _facts(BuildContext context) {
    final raw = log.details ?? const <String, dynamic>{};
    final facts = <String, String>{};
    // Names come before ids, so an id never replaces the name next to it.
    final keys = raw.keys.toList()
      ..sort((a, b) => (a.toLowerCase().endsWith('id') ? 1 : 0) - (b.toLowerCase().endsWith('id') ? 1 : 0));
    for (final key in keys) {
      final label = TimelineStepHelper.detailLabel(context, key);
      final value = '${raw[key] ?? ''}'.trim();
      if (label == null || value.isEmpty || facts.containsKey(label)) continue;
      facts[label] = _people.contains(key)
          ? people.nameOf(value, isArabic: context.isArabic)
          : TimelineStepHelper.detailValue(context, value);
    }
    return facts;
  }

  static String _span(Duration d, bool isAr) {
    final (days, hours, minutes) = (d.inDays, d.inHours % 24, d.inMinutes % 60);
    final parts = [
      if (days > 0) isAr ? '$days يوم' : '${days}d',
      if (hours > 0) isAr ? '$hours س' : '${hours}h',
      if (minutes > 0 && days == 0) isAr ? '$minutes د' : '${minutes}m',
    ].join(' ');
    return isAr ? 'بعد $parts' : '$parts later';
  }

  @override
  Widget build(BuildContext context) {
    final colors = CmmsColors.of(context);
    final isAr = context.isArabic;
    final color = TimelineStepHelper.getStepColor(log.stepName);
    final actor = people.actorOf(log, isArabic: isAr);
    final role = roleCodeLabel(actor.role, isAr);
    final facts = _facts(context);
    final note = _notes.map((k) => '${log.details?[k] ?? ''}'.trim()).firstWhere((t) => t.isNotEmpty, orElse: () => '');
    final muted = AppText.caption(context, color: colors.inkMuted).copyWith(fontSize: 12.5, height: 1.45);

    return IntrinsicHeight(
      child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        SizedBox(
          width: 34,
          child: Column(children: [
            CircleAvatar(
              radius: 17,
              backgroundColor: color,
              child: Icon(TimelineStepHelper.getStepIcon(log.stepName), color: Colors.white, size: 18),
            ),
            if (!isLast) Expanded(child: Container(width: 2, margin: const EdgeInsets.symmetric(vertical: 3), color: colors.border)),
          ]),
        ),
        const SizedBox(width: AppSpace.sm),
        Expanded(
          child: Padding(
            padding: EdgeInsets.only(top: 5, bottom: isLast ? 0 : AppSpace.md),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(crossAxisAlignment: CrossAxisAlignment.baseline, textBaseline: TextBaseline.alphabetic, children: [
                Expanded(
                  child: Text(
                    TimelineStepHelper.getLocalizedStepTitle(context, log.stepName),
                    style: AppText.heading(context).copyWith(fontSize: 15),
                  ),
                ),
                const SizedBox(width: AppSpace.xs),
                Text(
                  TimeOfDay.fromDateTime(log.recordedAt.toLocal()).format(context),
                  style: AppText.label(context).copyWith(fontWeight: FontWeight.w700),
                ),
              ]),
              Row(children: [
                Expanded(
                  child: Text(
                    [actor.name, if (role.isNotEmpty) role].join(' · '),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: muted,
                  ),
                ),
                if (after != null && after!.inMinutes > 0) Text(_span(after!, isAr), style: muted),
              ]),
              if (note.isNotEmpty)
                Padding(padding: const EdgeInsets.only(top: 4), child: Text(note, style: AppText.body(context).copyWith(fontSize: 14))),
              for (final fact in facts.entries)
                Padding(
                  padding: const EdgeInsets.only(top: 3),
                  child: Text.rich(TextSpan(children: [
                    TextSpan(text: '${fact.key}: ', style: muted),
                    TextSpan(text: fact.value, style: AppText.body(context).copyWith(fontSize: 13.5)),
                  ])),
                ),
            ]),
          ),
        ),
      ]),
    );
  }
}
