import 'package:flutter/material.dart';
import 'package:orning_and_evening_remembrances/core/localization/app_strings.dart';

/// Language + theme toggles rendered as translucent white pills so they sit on
/// the gradient login header.
class LoginTopBar extends StatelessWidget {
  final bool isDark;
  final bool isArabic;
  final VoidCallback onToggleLanguage;
  final VoidCallback onToggleTheme;

  const LoginTopBar({
    super.key,
    required this.isDark,
    required this.isArabic,
    required this.onToggleLanguage,
    required this.onToggleTheme,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        _buildThemeActionButton(context),
        const SizedBox(width: 8),
        _buildLanguageActionButton(context),
      ],
    );
  }

  Widget _pill({required Widget child, required VoidCallback onTap}) {
    return Material(
      color: Colors.white.withValues(alpha: 0.20),
      borderRadius: BorderRadius.circular(30),
      clipBehavior: Clip.antiAlias,
      child: InkWell(onTap: onTap, child: child),
    );
  }

  Widget _buildLanguageActionButton(BuildContext context) {
    final label = isArabic ? 'English' : 'عربي';
    final tooltip = isArabic ? 'Switch to English' : 'التحويل إلى العربية';
    return Tooltip(
      message: tooltip,
      child: _pill(
        onTap: onToggleLanguage,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
          child: Text(
            label,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 13,
              fontWeight: FontWeight.w800,
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildThemeActionButton(BuildContext context) {
    final tooltip = isDark
        ? context.tr('toggle_theme_to_light')
        : context.tr('toggle_theme_to_dark');
    return Tooltip(
      message: tooltip,
      child: _pill(
        onTap: onToggleTheme,
        child: Padding(
          padding: const EdgeInsets.all(10),
          child: Icon(
            isDark ? Icons.light_mode_rounded : Icons.dark_mode_rounded,
            size: 19,
            color: Colors.white,
          ),
        ),
      ),
    );
  }
}
