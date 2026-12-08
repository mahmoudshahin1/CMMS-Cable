import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import '../../../../core/design/cmms_colors.dart';
import '../../../../core/localization/app_strings.dart';
import '../../../../core/scope/department_scope_cubit.dart';
import '../../../../core/widgets/c_kit.dart';
import '../../../assets/domain/enums/department_type.dart';
import '../../../auth/domain/enums/user_role.dart';
import '../../../auth/domain/models/user_model.dart';

/// Scope & RBAC indicator banner displayed at the top of the Work Orders list
/// (Concept C soft card with tinted icon tile and count pill).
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
            'dept': userDept.localizedName(context.isArabic),
          }),
          subtitle: context.tr('dept_scope_sub'),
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

    return Padding(
      padding: const EdgeInsetsDirectional.fromSTEB(16, 4, 16, 0),
      child: Column(mainAxisSize: MainAxisSize.min, children: children),
    );
  }

  Widget _scopeCard({
    required BuildContext context,
    required IconData icon,
    required Color color,
    required String title,
    String? subtitle,
    required String badgeText,
  }) {
    return CCard(
      margin: const EdgeInsets.only(bottom: 10),
      radius: 18,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      child: Row(
        children: [
          CIconTile(icon: icon, color: color, size: 40),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: TextStyle(
                    color: cTitleColor(context),
                    fontWeight: FontWeight.w800,
                    fontSize: 13,
                  ),
                ),
                if (subtitle != null) ...[
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    style: TextStyle(color: cMutedColor(context), fontSize: 11),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(width: 8),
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
      subtitle: context.tr('tech_scope_sub'),
      badgeText: context.trArgs('ticket_count', {
        'count': scopedCount.toString(),
      }),
    );
  }

  Widget _buildUrgentAlert(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: CmmsColors.of(context).accent.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(18),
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
