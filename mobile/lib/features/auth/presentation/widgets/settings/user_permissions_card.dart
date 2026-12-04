import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../../core/design/app_typography.dart';
import '../../../../../core/design/cmms_colors.dart';
import '../../../../../core/design/components/components.dart';
import '../../../../../core/design/tokens.dart';
import '../../../../../core/localization/app_strings.dart';
import '../../../domain/enums/app_permission.dart';
import '../../../domain/models/user_model.dart';
import '../../cubit/auth_cubit.dart';

/// Displays the active RBAC capabilities granted to the current user inside an
/// [AppCard].
class UserPermissionsCard extends StatelessWidget {
  final UserModel user;

  const UserPermissionsCard({
    super.key,
    required this.user,
  });

  @override
  Widget build(BuildContext context) {
    final colors = CmmsColors.of(context);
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

    return AppCard(
      padding: const EdgeInsets.all(AppSpace.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SectionHeader(
            title: context.tr('c_settings_permissions'),
            count: permissions.length,
          ),
          const SizedBox(height: AppSpace.sm + 4),
          if (permissions.isEmpty)
            Text(
              context.tr('c_settings_no_perms'),
              style: AppText.caption(context).copyWith(color: colors.inkMuted),
            )
          else
            Wrap(
              spacing: AppSpace.xs + 2,
              runSpacing: AppSpace.xs + 2,
              children: permissions
                  .map(
                    (p) => Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: AppSpace.sm + 4,
                        vertical: AppSpace.xs + 2,
                      ),
                      decoration: BoxDecoration(
                        color: colors.surfaceAlt,
                        borderRadius: AppRadius.pillAll,
                        border: Border.all(color: colors.border),
                      ),
                      child: Text(
                        p,
                        style: AppText.caption(context).copyWith(
                          color: colors.ink,
                          fontWeight: FontWeight.w600,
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
