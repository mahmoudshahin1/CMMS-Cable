import 'package:flutter/material.dart';
import 'package:orning_and_evening_remembrances/core/design/tokens.dart';
import 'package:orning_and_evening_remembrances/core/localization/app_strings.dart';

/// Language + theme toggles rendered as translucent white controls on the
/// hero login header, each meeting the ≥ 48 dp touch target.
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
        const SizedBox(width: AppSpace.xs + 2),
        _buildLanguageActionButton(context),
      ],
    );
  }

  Widget _pill({
    required Widget child,
    required VoidCallback onTap,
    required String label,
  }) {
    return Semantics(
      button: true,
      label: label,
      child: Material(
        color: Colors.white.withValues(alpha: 0.18),
        borderRadius: AppRadius.pillAll,
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
            child: Center(child: child),
          ),
        ),
      ),
    );
  }

  Widget _buildLanguageActionButton(BuildContext context) {
    final label = isArabic ? 'English' : 'عربي';
    final tooltip = isArabic ? 'Switch to English' : 'التحويل إلى العربية';
    return Tooltip(
      message: tooltip,
      child: _pill(
        label: tooltip,
        onTap: onToggleLanguage,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: AppSpace.md),
          child: Text(
            label,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 13,
              fontWeight: FontWeight.w700,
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
        label: tooltip,
        onTap: onToggleTheme,
        child: Icon(
          isDark ? Icons.light_mode_rounded : Icons.dark_mode_rounded,
          size: AppIconSize.md,
          color: Colors.white,
        ),
      ),
    );
  }
}
