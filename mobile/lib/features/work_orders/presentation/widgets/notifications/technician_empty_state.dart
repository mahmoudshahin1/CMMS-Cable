import 'package:flutter/material.dart';

import '../../../../../core/localization/app_strings.dart';
import '../../../../../core/theme/c_palette.dart';
import '../../../../../core/widgets/c_kit.dart';

/// Clean placeholder view when the technician has no tickets assigned.
class TechnicianEmptyState extends StatelessWidget {
  const TechnicianEmptyState({super.key});

  @override
  Widget build(BuildContext context) {
    return CCard(
      padding: const EdgeInsets.symmetric(vertical: 40, horizontal: 24),
      child: Column(
        children: [
          const CIconTile(
            icon: Icons.assignment_turned_in_rounded,
            color: CPalette.done,
            size: 72,
          ),
          const SizedBox(height: 16),
          Text(
            context.tr('no_tickets_assigned_tech'),
            textAlign: TextAlign.center,
            style: TextStyle(
              color: cTitleColor(context),
              fontSize: 16,
              fontWeight: FontWeight.w900,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            context.tr('no_tickets_assigned_sub'),
            textAlign: TextAlign.center,
            style: TextStyle(color: cMutedColor(context), fontSize: 12.5),
          ),
        ],
      ),
    );
  }
}
