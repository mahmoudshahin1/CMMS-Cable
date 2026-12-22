import 'package:flutter/material.dart';

import '../../../../../core/departments/department_catalog.dart';
import '../../../../../core/design/app_typography.dart';
import '../../../../../core/design/cmms_colors.dart';
import '../../../../../core/design/components/components.dart';
import '../../../../../core/design/tokens.dart';
import '../../../../../core/localization/app_strings.dart';
import '../../../domain/models/user_model.dart';
import '../home/home_kit.dart';

/// Profile card showing the user's initial avatar, full name, role · department,
/// and email address.
class UserProfileCard extends StatelessWidget {
  final UserModel user;

  const UserProfileCard({
    super.key,
    required this.user,
  });

  @override
  Widget build(BuildContext context) {
    final colors = CmmsColors.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final role = homeRoleLabel(context, user);
    final departments = [
      for (final code in user.allDepartmentCodes) DepartmentCatalog.labelFor(code, isArabic: context.isArabic),
    ];
    final subtitle = [role, ...departments].join(' · ');
    final initial = homeFirstName(context, user).characters.first;

    return AppCard(
      padding: const EdgeInsets.all(AppSpace.md),
      child: Row(
        children: [
          Container(
            width: 56,
            height: 56,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: colors.brand.withValues(alpha: isDark ? 0.22 : 0.12),
              border: Border.all(
                color: colors.brand.withValues(alpha: 0.4),
                width: 1.5,
              ),
            ),
            child: Text(
              initial,
              style: AppText.title(context).copyWith(color: colors.brand),
            ),
          ),
          const SizedBox(width: AppSpace.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  user.name,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: AppText.title(context).copyWith(color: colors.ink),
                ),
                const SizedBox(height: 2),
                Text(
                  subtitle,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: AppText.label(context).copyWith(color: colors.brand),
                ),
                if (user.email.isNotEmpty) ...[
                  const SizedBox(height: 2),
                  Text(
                    user.email,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    textDirection: TextDirection.ltr,
                    style: AppText.caption(context)
                        .copyWith(color: colors.inkMuted),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}
