import 'package:flutter/material.dart';
import '../../../../core/design/app_typography.dart';
import '../../../../core/design/cmms_colors.dart';
import '../../../../core/localization/app_strings.dart';
import '../../../../core/scope/department_scope_cubit.dart';
import '../../../../core/design/tokens.dart';
import '../../../../core/widgets/c_kit.dart';
import '../../../assets/domain/enums/department_type.dart';
import '../../../auth/domain/enums/user_role.dart';
import '../../../auth/domain/models/user_model.dart';

/// One-line scope indicator at the top of the Work Orders list: whose orders
/// these are and how many.
class WorkOrderScopeBanner extends StatelessWidget {
  final UserModel? currentUser;
  final int scopedCount;
  final int allCount;
  final int pendingAssignmentsCount;

  const WorkOrderScopeBanner({
    super.key,
    required this.currentUser,
    required this.scopedCount,
    required this.allCount,
    required this.pendingAssignmentsCount,
  });

  @override
  Widget build(BuildContext context) {
    final scope = DepartmentScopeCubit.maybeOf(context);
    final isTech = currentUser?.role == UserRole.maintenanceTech;
    final isPlantManager = currentUser?.role == UserRole.plantManager;
    final userDept = currentUser?.department;
    final hasDeptScope = DepartmentScopeCubit.evalLockedToOwnDept(
      currentUser,
      showOther: scope?.state ?? false,
    );

    final children = <Widget>[
      if (hasDeptScope && userDept != null)
        _scopeCard(
          context: context,
          icon: Icons.shield_outlined,
          color: CmmsColors.of(context).brand,
          title: context.trArgs('dept_scope_label', {
            'dept': currentUser!.allDepartments
                .map((d) => d.localizedName(context.isArabic))
                .join(context.isArabic ? '، ' : ', '),
          }),
          badgeText: context.trArgs('ticket_count', {
            'count': scopedCount.toString(),
          }),
        ),
      if (isPlantManager)
        _scopeCard(
          context: context,
          icon: Icons.admin_panel_settings_rounded,
          color: CmmsColors.of(context).success,
          title: context.tr('plant_mgr_scope'),
          badgeText: context.trArgs('ticket_count', {
            'count': allCount.toString(),
          }),
        ),
      if (isTech) _buildTechnicianCard(context),
      if (isTech && pendingAssignmentsCount > 0) _buildUrgentAlert(context),
    ];

    if (children.isEmpty) return const SizedBox.shrink();

    return Column(mainAxisSize: MainAxisSize.min, children: children);
  }

  Widget _scopeCard({
    required BuildContext context,
    required IconData icon,
    required Color color,
    required String title,
    required String badgeText,
  }) {
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpace.xs),
      child: Row(
        children: [
          Icon(icon, color: color, size: AppIconSize.sm),
          const SizedBox(width: AppSpace.xs),
          Expanded(
            child: Text(
              title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AppText.label(context).copyWith(
                color: cTitleColor(context),
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          const SizedBox(width: AppSpace.xs),
          CStatusPill(label: badgeText, color: color),
        ],
      ),
    );
  }

  Widget _buildTechnicianCard(BuildContext context) {
    final isElectrical = currentUser?.speciality == 'Electrical';
    return _scopeCard(
      context: context,
      icon: isElectrical ? Icons.bolt_rounded : Icons.build_circle_rounded,
      color: isElectrical ? CmmsColors.of(context).info : CmmsColors.of(context).brand,
      title: isElectrical
          ? context.tr('tech_scope_electrical')
          : context.tr('tech_scope_mechanical'),
      badgeText: context.trArgs('ticket_count', {
        'count': scopedCount.toString(),
      }),
    );
  }

  Widget _buildUrgentAlert(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: AppSpace.xs),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: CmmsColors.of(context).accent.withValues(alpha: 0.12),
        borderRadius: AppRadius.mdAll,
      ),
      child: Row(
        children: [
          Icon(
            Icons.warning_amber_rounded,
            color: CmmsColors.of(context).accent,
            size: 22,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              context.trArgs('pending_assignments_msg', {
                'count': pendingAssignmentsCount.toString(),
              }),
              style: TextStyle(
                color: cTitleColor(context),
                fontSize: 12,
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
