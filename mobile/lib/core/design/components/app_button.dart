import 'package:flutter/material.dart';

import '../app_typography.dart';
import '../cmms_colors.dart';
import '../tokens.dart';

/// Visual hierarchy variants for [AppButton].
enum AppButtonVariant {
  /// High-emphasis primary action (brand fill, white text).
  primary,

  /// Medium-emphasis secondary action (tinted brand surface, brand text).
  tonal,

  /// Low-emphasis bordered action (transparent fill, hairline border).
  outline,

  /// Destructive action (red outline & red text on surface).
  danger,

  /// Minimal inline action (text only).
  text,
}

/// Unified button component for CMMS-Cable.
///
/// Guarantees a minimum 48 dp touch target (52 dp when [large] is true),
/// consistent loading state, and accessible [Semantics].
class AppButton extends StatelessWidget {
  final String label;
  final VoidCallback? onPressed;
  final AppButtonVariant variant;
  final IconData? icon;
  final bool loading;
  final bool expanded;
  final bool large;
  final bool fitLabel;
  final String? semanticsLabel;

  const AppButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.variant = AppButtonVariant.primary,
    this.icon,
    this.loading = false,
    this.expanded = false,
    this.large = false,
    this.fitLabel = false,
    this.semanticsLabel,
  });

  const AppButton.primary({
    super.key,
    required this.label,
    required this.onPressed,
    this.icon,
    this.loading = false,
    this.expanded = false,
    this.large = false,
    this.fitLabel = false,
    this.semanticsLabel,
  }) : variant = AppButtonVariant.primary;

  const AppButton.tonal({
    super.key,
    required this.label,
    required this.onPressed,
    this.icon,
    this.loading = false,
    this.expanded = false,
    this.large = false,
    this.fitLabel = false,
    this.semanticsLabel,
  }) : variant = AppButtonVariant.tonal;

  const AppButton.outline({
    super.key,
    required this.label,
    required this.onPressed,
    this.icon,
    this.loading = false,
    this.expanded = false,
    this.large = false,
    this.fitLabel = false,
    this.semanticsLabel,
  }) : variant = AppButtonVariant.outline;

  const AppButton.danger({
    super.key,
    required this.label,
    required this.onPressed,
    this.icon,
    this.loading = false,
    this.expanded = false,
    this.large = false,
    this.fitLabel = false,
    this.semanticsLabel,
  }) : variant = AppButtonVariant.danger;

  const AppButton.text({
    super.key,
    required this.label,
    required this.onPressed,
    this.icon,
    this.loading = false,
    this.expanded = false,
    this.large = false,
    this.fitLabel = false,
    this.semanticsLabel,
  }) : variant = AppButtonVariant.text;

  @override
  Widget build(BuildContext context) {
    final colors = CmmsColors.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final effectiveOnPressed = loading ? null : onPressed;
    final height = large ? 52.0 : 48.0;
    final minSize = Size(expanded ? double.infinity : 48.0, height);

    final Color bg;
    final Color fg;
    final BorderSide side;

    switch (variant) {
      case AppButtonVariant.primary:
        bg = colors.brand;
        fg = colors.onBrand;
        side = BorderSide.none;
      case AppButtonVariant.tonal:
        bg = colors.brand.withValues(alpha: isDark ? 0.22 : 0.12);
        fg = isDark ? colors.brand : colors.brandStrong;
        side = BorderSide.none;
      case AppButtonVariant.outline:
        bg = Colors.transparent;
        fg = colors.ink;
        side = BorderSide(color: colors.border, width: 1.2);
      case AppButtonVariant.danger:
        bg = colors.danger.withValues(alpha: isDark ? 0.14 : 0.06);
        fg = colors.danger;
        side = BorderSide(
          color: colors.danger.withValues(alpha: 0.6),
          width: 1.2,
        );
      case AppButtonVariant.text:
        bg = Colors.transparent;
        fg = colors.brand;
        side = BorderSide.none;
    }

    final textStyle = AppText.label(context).copyWith(
      inherit: false,
      fontSize: 15,
      fontWeight: FontWeight.w700,
      color: fg,
    );

    final child = loading
        ? SizedBox(
            width: 20,
            height: 20,
            child: CircularProgressIndicator(
              strokeWidth: 2.2,
              valueColor: AlwaysStoppedAnimation<Color>(fg),
            ),
          )
        : fitLabel
        ? FittedBox(
            fit: BoxFit.scaleDown,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                if (icon != null) ...[
                  Icon(icon, size: AppIconSize.md),
                  const SizedBox(width: AppSpace.xs),
                ],
                Text(
                  label,
                  maxLines: 1,
                  softWrap: false,
                  textAlign: TextAlign.center,
                ),
              ],
            ),
          )
        : Row(
            mainAxisSize: MainAxisSize.min,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              if (icon != null) ...[
                Icon(icon, size: AppIconSize.md),
                const SizedBox(width: AppSpace.xs),
              ],
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.center,
                ),
              ),
            ],
          );

    final style = ButtonStyle(
      backgroundColor: WidgetStateProperty.resolveWith((states) {
        if (states.contains(WidgetState.disabled)) {
          if (variant == AppButtonVariant.text ||
              variant == AppButtonVariant.outline) {
            return Colors.transparent;
          }
          return colors.surfaceAlt;
        }
        return bg;
      }),
      foregroundColor: WidgetStateProperty.resolveWith((states) {
        if (states.contains(WidgetState.disabled)) {
          return colors.inkMuted.withValues(alpha: 0.6);
        }
        return fg;
      }),
      side: WidgetStateProperty.resolveWith((states) {
        if (side == BorderSide.none) return BorderSide.none;
        if (states.contains(WidgetState.disabled)) {
          return BorderSide(color: colors.border.withValues(alpha: 0.6));
        }
        return side;
      }),
      minimumSize: WidgetStatePropertyAll(minSize),
      padding: const WidgetStatePropertyAll(
        EdgeInsets.symmetric(horizontal: AppSpace.md, vertical: AppSpace.xs),
      ),
      elevation: const WidgetStatePropertyAll(AppElevation.none),
      shape: const WidgetStatePropertyAll(
        RoundedRectangleBorder(borderRadius: AppRadius.mdAll),
      ),
      textStyle: WidgetStatePropertyAll(textStyle),
    );

    final button = ElevatedButton(
      onPressed: effectiveOnPressed,
      style: style,
      child: child,
    );

    return Semantics(
      button: true,
      enabled: effectiveOnPressed != null,
      label: semanticsLabel ?? label,
      child: expanded ? SizedBox(width: double.infinity, child: button) : button,
    );
  }
}
