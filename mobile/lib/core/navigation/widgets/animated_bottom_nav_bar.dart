import 'package:flutter/material.dart';

import '../../design/cmms_colors.dart';
import '../../design/tokens.dart';
import '../role_nav_config.dart';

/// Standard Material 3 bottom navigation bar (64 dp height, always-visible
/// labels, badges, and hairline top border). Uses [CmmsColors.surface] in both
/// light and dark themes.
class AnimatedBottomNavBar extends StatelessWidget {
  final List<RoleNavTab> tabs;
  final int selectedIndex;
  final ValueChanged<int> onTabSelected;

  const AnimatedBottomNavBar({
    super.key,
    required this.tabs,
    required this.selectedIndex,
    required this.onTabSelected,
  });

  @override
  Widget build(BuildContext context) {
    final colors = CmmsColors.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;

    Widget buildIcon(RoleNavTab tab, {required bool selected}) {
      Widget icon = Icon(
        tab.icon,
        size: AppIconSize.md,
        color: selected ? colors.brand : colors.inkMuted,
      );
      if (tab.badgeCount > 0) {
        icon = Badge(
          label: Text('${tab.badgeCount}'),
          backgroundColor: colors.danger,
          textColor: Colors.white,
          child: icon,
        );
      }
      return icon;
    }

    return DecoratedBox(
      decoration: BoxDecoration(
        color: colors.surface,
        border: Border(top: BorderSide(color: colors.border)),
      ),
      child: NavigationBar(
        height: 64,
        selectedIndex: selectedIndex,
        onDestinationSelected: onTabSelected,
        backgroundColor: colors.surface,
        surfaceTintColor: Colors.transparent,
        elevation: AppElevation.none,
        indicatorColor: colors.brand.withValues(alpha: isDark ? 0.22 : 0.12),
        labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
        destinations: [
          for (final tab in tabs)
            NavigationDestination(
              icon: buildIcon(tab, selected: false),
              selectedIcon: buildIcon(tab, selected: true),
              label: tab.label,
            ),
        ],
      ),
    );
  }
}
