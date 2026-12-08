import 'package:flutter/material.dart';
import '../../design/cmms_colors.dart';
import '../../localization/app_strings.dart';
import '../../../features/auth/domain/enums/user_role.dart';
import '../../../features/auth/presentation/widgets/role_guard.dart';
import '../../../features/work_orders/presentation/screens/create_repair_request_screen.dart';
import '../../sync/presentation/sync_status_badge.dart';

/// Desktop top bar with breadcrumb navigation and quick-action buttons.
/// Displayed above the main content area on wide-screen layouts (≥850px).
class DesktopTopbar extends StatelessWidget {
  final String currentPageLabel;

  const DesktopTopbar({
    super.key,
    required this.currentPageLabel,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 60,
      padding: const EdgeInsets.symmetric(horizontal: 20),
      decoration: BoxDecoration(
        color: (Theme.of(context).brightness == Brightness.dark) ? CmmsColors.of(context).bg : Colors.white,
        border: Border(
          bottom: BorderSide(color: CmmsColors.of(context).border),
        ),
      ),
      child: Row(
        children: [
          // Breadcrumbs
          Flexible(
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  'Energya Cables  /  ',
                  style: TextStyle(
                    color: CmmsColors.of(context).inkMuted,
                    fontSize: 13,
                    fontWeight: FontWeight.w500,
                  ),
                ),
                Flexible(
                  child: Text(
                    currentPageLabel,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: CmmsColors.of(context).ink,
                      fontSize: 13,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
              ],
            ),
          ),
          const Spacer(),
          const SyncStatusBadge(),
          const SizedBox(width: 16),
          RoleGuard(
            allowedRoles: const [
              UserRole.operator,
              UserRole.productionSupervisor,
              UserRole.productionEngineer,
              UserRole.maintenanceSupervisor,
              UserRole.maintenanceEngineer,
            ],
            child: ElevatedButton.icon(
              onPressed: () {
                Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (context) => const CreateRepairRequestScreen(),
                  ),
                );
              },
              style: ElevatedButton.styleFrom(
                backgroundColor: CmmsColors.of(context).accent,
                foregroundColor: Colors.white,
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 8,
                ),
              ),
              icon: const Icon(Icons.add_task_rounded, size: 16),
              label: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  context.tr('repair_request_btn'),
                  style: const TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: 12,
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
