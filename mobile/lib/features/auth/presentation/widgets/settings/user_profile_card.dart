import 'package:flutter/material.dart';

import '../../../../../core/localization/app_strings.dart';
import '../../../domain/models/user_model.dart';
import '../../../../assets/domain/enums/department_type.dart';
import '../home/home_kit.dart';

/// Profile block shown inside the gradient settings header: round avatar with
/// the user's initial, name, and "role · department" line.
class UserProfileCard extends StatelessWidget {
  final UserModel user;

  const UserProfileCard({
    super.key,
    required this.user,
  });

  @override
  Widget build(BuildContext context) {
    final role = homeRoleLabel(context, user);
    final dept = user.department?.localizedName(context.isArabic);
    final subtitle = [role, if (dept != null) dept].join(' · ');
    final initial = homeFirstName(context, user).characters.first;

    return Row(
      children: [
        Container(
          width: 72,
          height: 72,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: Colors.white.withValues(alpha: 0.20),
            border: Border.all(color: Colors.white, width: 2.5),
          ),
          child: Text(
            initial,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 28,
              fontWeight: FontWeight.w900,
            ),
          ),
        ),
        const SizedBox(width: 16),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                user.name,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 20,
                  fontWeight: FontWeight.w900,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                subtitle,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: Colors.white.withValues(alpha: 0.85),
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
