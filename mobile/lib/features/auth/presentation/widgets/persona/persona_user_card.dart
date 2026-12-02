import 'package:flutter/material.dart';
import '../../../domain/models/user_model.dart';
import '../../../domain/enums/user_role.dart';
import '../../../../assets/domain/enums/department_type.dart';
import '../../../../../core/localization/app_strings.dart';
import '../../../../../core/widgets/c_kit.dart';
import '../home/home_kit.dart';

/// One selectable role row in the persona switcher: tinted icon tile, role
/// title (bold) and "name - department" line on a soft filled card.
class PersonaUserCard extends StatelessWidget {
  final UserModel user;
  final bool isSelected;
  final VoidCallback onTap;

  const PersonaUserCard({
    super.key,
    required this.user,
    required this.isSelected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final role = user.role;
    final roleColor = role.roleColor;
    final dept = user.department?.localizedName(context.isArabic) ??
        user.speciality;
    final subtitle = dept == null ? user.name : '${user.name} - $dept';

    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Material(
        color: isSelected
            ? roleColor.withValues(alpha: 0.12)
            : cFieldColor(context),
        borderRadius: BorderRadius.circular(18),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(18),
              border: isSelected
                  ? Border.all(color: roleColor, width: 1.4)
                  : null,
            ),
            child: Row(
              children: [
                CIconTile(icon: Icons.person_outline_rounded, color: roleColor),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        homeRoleLabel(context, user),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: cTitleColor(context),
                          fontWeight: FontWeight.w900,
                          fontSize: 15,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        subtitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: cMutedColor(context),
                          fontSize: 12,
                        ),
                      ),
                    ],
                  ),
                ),
                if (isSelected)
                  Icon(Icons.check_circle_rounded, color: roleColor, size: 22),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
