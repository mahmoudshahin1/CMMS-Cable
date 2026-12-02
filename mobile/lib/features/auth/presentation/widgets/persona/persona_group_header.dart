import 'package:flutter/material.dart';

import '../../../../../core/widgets/c_kit.dart';

/// Small muted section heading inside the persona switcher sheet.
class PersonaGroupHeader extends StatelessWidget {
  final IconData icon;
  final String title;
  final Color color;

  const PersonaGroupHeader({
    super.key,
    required this.icon,
    required this.title,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10, top: 6),
      child: Row(
        children: [
          Icon(icon, color: color, size: 16),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              title,
              style: TextStyle(
                color: cMutedColor(context),
                fontWeight: FontWeight.w800,
                fontSize: 12.5,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
