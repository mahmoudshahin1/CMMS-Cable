import 'package:flutter/material.dart';

import '../../../../../core/localization/app_strings.dart';
import '../../../../../core/widgets/c_brand_header.dart';
import '../../../../../core/widgets/c_kit.dart';
import '../../../../auth/domain/models/user_model.dart';

/// Concept C greeting header for the technician inbox: time-of-day greeting,
/// speciality line, optional trailing action and glass stat tiles.
class TechnicianGreetingCard extends StatelessWidget {
  final UserModel currentUser;
  final int newAssignmentsCount;
  final int inProgressCount;
  final int completedCount;
  final List<Widget> actions;

  const TechnicianGreetingCard({
    super.key,
    required this.currentUser,
    required this.newAssignmentsCount,
    this.inProgressCount = 0,
    this.completedCount = 0,
    this.actions = const [],
  });

  @override
  Widget build(BuildContext context) {
    final top = MediaQuery.of(context).padding.top;
    final firstName = currentUser.name.trim().split(RegExp(r'\s+')).first;
    final morning = DateTime.now().hour < 12;
    final greeting = context.trArgs(
      morning ? 'cwo_good_morning' : 'cwo_good_evening',
      {'name': firstName},
    );
    final speciality = context.trArgs('maint_dept_speciality', {
      'spec': currentUser.speciality ?? context.tr('maint_tech_default'),
    });

    return CBrandHeader(
      padding: EdgeInsetsDirectional.fromSTEB(18, 14 + top, 18, 46),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  greeting,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 21,
                    fontWeight: FontWeight.w900,
                  ),
                ),
              ),
              for (final a in actions) ...[const SizedBox(width: 8), a],
            ],
          ),
          const SizedBox(height: 4),
          Text(
            '${context.tr('cwo_greeting_sub')} · $speciality',
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: Colors.white.withValues(alpha: 0.85),
              fontSize: 12.5,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 16),
          CGlassStatRow(
            stats: [
              (
                value: '$newAssignmentsCount',
                label: context.tr('cwo_stat_new_tasks'),
              ),
              (
                value: '$inProgressCount',
                label: context.tr('cwo_stat_in_progress'),
              ),
              (
                value: '$completedCount',
                label: context.tr('cwo_stat_completed'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
