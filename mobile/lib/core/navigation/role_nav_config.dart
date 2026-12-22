import 'package:flutter/material.dart';
import '../config/app_config.dart';
import '../design/cmms_colors.dart';
import '../../features/auth/domain/enums/user_role.dart';
import '../../features/auth/presentation/screens/operator_home_screen.dart';
import '../../features/auth/presentation/screens/supervisor_home_screen.dart';
import '../../features/auth/presentation/screens/engineer_home_screen.dart';
import '../../features/auth/presentation/screens/production_supervisor_home_screen.dart';
import '../../features/auth/presentation/screens/technician_home_screen.dart';
import '../../features/assets/presentation/screens/plant_overview_screen.dart';
import '../../features/work_orders/presentation/screens/work_orders_list_screen.dart';
import '../../features/work_orders/presentation/screens/technician_notifications_screen.dart';
import '../../features/analytics/presentation/screens/plant_analytics_screen.dart';
import '../localization/app_strings.dart';

/// Atomic model representing a single navigation tab in the app.
class RoleNavTab {
  final IconData icon;
  final String label;
  final int badgeCount;

  const RoleNavTab({
    required this.icon,
    required this.label,
    this.badgeCount = 0,
  });
}

/// Provides role-based navigation configuration, screens, and localized tabs.
class RoleNavConfig {
  final List<Widget> screens;
  final List<RoleNavTab> tabs;

  /// For each tab, its place before the ones the admin hid were taken out.
  final List<int> slots;

  const RoleNavConfig({
    required this.screens,
    required this.tabs,
    this.slots = const [0, 1, 2, 3],
  });

  /// Without the pages the admin hid from this role; home always stays.
  RoleNavConfig _allowed(Map<int, String> pageOf) {
    final keep = [
      for (var i = 0; i < tabs.length; i++)
        if (pageOf[i] == null || AppConfig.instance.can(pageOf[i]!, orElse: true)) i,
    ];
    return RoleNavConfig(
      screens: [for (final i in keep) screens[i]],
      tabs: [for (final i in keep) tabs[i]],
      slots: keep,
    );
  }

  /// Backward-compatible getter returning standard [BottomNavigationBarItem]s.
  List<BottomNavigationBarItem> get navItems => tabs.map((tab) {
        Widget iconWidget = Icon(tab.icon);
        if (tab.badgeCount > 0) {
          iconWidget = Badge(
            label: Text('${tab.badgeCount}'),
            backgroundColor: CmmsColors.light.danger,
            child: iconWidget,
          );
        }
        return BottomNavigationBarItem(
          icon: iconWidget,
          label: tab.label,
        );
      }).toList();

  /// Items formatted for the desktop sidebar navigation.
  List<({IconData icon, String label})> get sidebarItems =>
      tabs.map((tab) => (icon: tab.icon, label: tab.label)).toList();

  static RoleNavConfig build(
    BuildContext context,
    UserRole role,
    int assignedCount,
  ) {
    switch (role) {
      case UserRole.maintenanceTech:
        return RoleNavConfig(
          screens: const [
            TechnicianHomeScreen(),
            WorkOrdersListScreen(assignedOnly: true),
            TechnicianNotificationsScreen(),
          ],
          tabs: [
            RoleNavTab(
              icon: Icons.home_rounded,
              label: context.tr('tab_home'),
            ),
            RoleNavTab(
              icon: Icons.assignment_turned_in_rounded,
              label: context.tr('tab_my_tasks'),
            ),
            RoleNavTab(
              icon: Icons.notifications_active_rounded,
              label: context.tr('tab_notifications'),
              badgeCount: assignedCount,
            ),
          ],
        );

      case UserRole.operator:
        return RoleNavConfig(
          screens: const [
            OperatorHomeScreen(),
            PlantOverviewScreen(),
            WorkOrdersListScreen(),
          ],
          tabs: [
            RoleNavTab(
              icon: Icons.home_rounded,
              label: context.tr('tab_home'),
            ),
            RoleNavTab(
              icon: Icons.factory_rounded,
              label: context.tr('tab_factory'),
            ),
            RoleNavTab(
              icon: Icons.build_rounded,
              label: context.tr('tab_work_orders'),
            ),
          ],
        )._allowed(const {1: 'page_plant'});

      case UserRole.productionSupervisor:
        return RoleNavConfig(
          screens: const [
            ProductionSupervisorHomeScreen(),
            WorkOrdersListScreen(),
          ],
          tabs: [
            RoleNavTab(
              icon: Icons.home_rounded,
              label: context.tr('tab_home'),
            ),
            RoleNavTab(
              icon: Icons.build_rounded,
              label: context.tr('tab_work_orders'),
            ),
          ],
        );

      case UserRole.maintenanceSupervisor:
      case UserRole.maintenanceEngineer:
      case UserRole.productionEngineer:
      case UserRole.plantManager:
        return RoleNavConfig(
          screens: [
            if (role == UserRole.maintenanceSupervisor)
              const SupervisorHomeScreen()
            else
              const EngineerHomeScreen(),
            const PlantOverviewScreen(),
            const WorkOrdersListScreen(),
            const PlantAnalyticsScreen(),
          ],
          tabs: [
            RoleNavTab(
              icon: Icons.home_rounded,
              label: context.tr('tab_home'),
            ),
            RoleNavTab(
              icon: Icons.factory_rounded,
              label: context.tr('tab_factory'),
            ),
            RoleNavTab(
              icon: Icons.build_rounded,
              label: context.tr('tab_work_orders'),
            ),
            RoleNavTab(
              icon: Icons.bar_chart_rounded,
              label: context.tr('tab_analytics'),
            ),
          ],
        )._allowed(const {1: 'page_plant', 3: 'page_analytics'});
    }
  }
}
