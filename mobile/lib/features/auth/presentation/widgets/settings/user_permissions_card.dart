import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../../core/localization/app_strings.dart';
import '../../../../../core/widgets/c_kit.dart';
import '../../../domain/enums/app_permission.dart';
import '../../../domain/models/user_model.dart';
import '../../cubit/auth_cubit.dart';

/// Displays the active RBAC capabilities granted to the current user as a
/// wrap of soft pills inside a white card.
class UserPermissionsCard extends StatelessWidget {
  final UserModel user;

  const UserPermissionsCard({
    super.key,
    required this.user,
  });

  @override
  Widget build(BuildContext context) {
    final permissions = <String>[];
    final authCubit = context.read<AuthCubit>();

    if (authCubit.can(AppPermission.logDowntime)) {
      permissions.add(context.tr('perm_log_downtime'));
    }
    if (authCubit.can(AppPermission.assignTechnician)) {
      permissions.add(context.tr('perm_assign_tech'));
    }
    if (authCubit.can(AppPermission.startRepair)) {
      permissions.add(context.tr('perm_start_repair'));
    }
    if (authCubit.can(AppPermission.addSpareParts)) {
      permissions.add(context.tr('perm_spare_parts'));
    }
    if (authCubit.can(AppPermission.completeRepair)) {
      permissions.add(context.tr('perm_complete_repair'));
    }
    if (authCubit.can(AppPermission.confirmTestRun)) {
      permissions.add(context.tr('perm_confirm_test'));
    }
    if (authCubit.can(AppPermission.reclassifyDowntime)) {
      permissions.add(context.tr('perm_reclassify'));
    }
    if (authCubit.can(AppPermission.approveAndClose)) {
      permissions.add(context.tr('perm_approve_close'));
    }
    if (authCubit.can(AppPermission.viewAnalytics)) {
      permissions.add(context.tr('perm_view_analytics'));
    }

    return CCard(
      padding: const EdgeInsets.fromLTRB(18, 16, 18, 18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            context.tr('c_settings_permissions'),
            style: TextStyle(
              color: cMutedColor(context),
              fontSize: 13,
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 12),
          if (permissions.isEmpty)
            Text(
              context.tr('c_settings_no_perms'),
              style: TextStyle(color: cMutedColor(context), fontSize: 12),
            )
          else
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: permissions
                  .map(
                    (p) => Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 8,
                      ),
                      decoration: BoxDecoration(
                        color: cFieldColor(context),
                        borderRadius: BorderRadius.circular(20),
                      ),
                      child: Text(
                        p,
                        style: TextStyle(
                          color: cMutedColor(context),
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  )
                  .toList(),
            ),
        ],
      ),
    );
  }
}
