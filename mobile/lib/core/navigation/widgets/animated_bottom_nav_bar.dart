import 'package:flutter/material.dart';
import '../role_nav_config.dart';
import '../../theme/app_colors.dart';
import '../../theme/c_palette.dart';

/// Concept C "Modern Sky" bottom navigation: a navy pill that floats above the
/// content. The selected tab shows a sky-blue icon with a bold white label on a
/// soft highlight; inactive tabs are muted slate.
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

  static const Color _inactive = Color(0xFF8FA3C0);

  @override
  Widget build(BuildContext context) {
    final dark = context.isDarkMode;
    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
        child: Container(
          height: 64,
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
          decoration: BoxDecoration(
            color: CPalette.navy,
            borderRadius: BorderRadius.circular(32),
            border: dark
                ? Border.all(color: AppColors.slateBorder.withValues(alpha: 0.6))
                : null,
            boxShadow: [
              BoxShadow(
                color: CPalette.navy.withValues(alpha: dark ? 0.5 : 0.28),
                blurRadius: 18,
                offset: const Offset(0, 8),
              ),
            ],
          ),
          child: Row(
            children: [
              for (var i = 0; i < tabs.length; i++)
                Expanded(
                  child: _NavItem(
                    tab: tabs[i],
                    selected: i == selectedIndex,
                    onTap: () => onTabSelected(i),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _NavItem extends StatelessWidget {
  final RoleNavTab tab;
  final bool selected;
  final VoidCallback onTap;

  const _NavItem({
    required this.tab,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final color = selected ? CPalette.sky : AnimatedBottomNavBar._inactive;

    Widget icon = Icon(tab.icon, size: 22, color: color);
    if (tab.badgeCount > 0) {
      icon = Badge(
        label: Text('${tab.badgeCount}'),
        backgroundColor: CPalette.critical,
        child: icon,
      );
    }

    return Semantics(
      button: true,
      selected: selected,
      label: tab.label,
      child: InkWell(
        onTap: onTap,
        customBorder: const StadiumBorder(),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOut,
          decoration: BoxDecoration(
            color: selected
                ? Colors.white.withValues(alpha: 0.08)
                : Colors.transparent,
            borderRadius: BorderRadius.circular(26),
          ),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              icon,
              const SizedBox(height: 3),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4),
                child: Text(
                  tab.label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: selected ? Colors.white : AnimatedBottomNavBar._inactive,
                    fontSize: 11,
                    fontWeight: selected ? FontWeight.w800 : FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
