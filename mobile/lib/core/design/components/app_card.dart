import 'package:flutter/material.dart';

import '../cmms_colors.dart';
import '../tokens.dart';
import 'motion.dart';

/// Surface styles for [AppCard].
enum AppCardVariant {
  /// Solid surface with no border and subtle elevation 0.
  plain,

  /// Solid surface with a crisp 1 dp hairline border (default).
  outlined,

  /// Outlined surface with a 4 dp logical-start status/accent stripe.
  accentEdge,

  /// High-emphasis hero card tinted with the brand surface.
  hero,
}

/// Unified container for grouping a record or form section.
///
/// Uses hairline borders instead of heavy shadows and avoids card-in-card
/// stacking. Interactive cards guarantee a minimum 48 dp height and expose
/// semantic button metadata.
class AppCard extends StatelessWidget {
  final Widget child;
  final AppCardVariant variant;
  final Color? accentColor;
  final EdgeInsetsGeometry padding;
  final VoidCallback? onTap;
  final String? semanticsLabel;
  final double borderRadius;

  const AppCard({
    super.key,
    required this.child,
    this.variant = AppCardVariant.outlined,
    this.accentColor,
    this.padding = const EdgeInsets.all(AppSpace.sm),
    this.onTap,
    this.semanticsLabel,
    this.borderRadius = AppRadius.md,
  });

  @override
  Widget build(BuildContext context) {
    final colors = CmmsColors.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final radius = BorderRadius.circular(borderRadius);
    final stripeColor = accentColor ?? colors.brand;

    final Color bg;
    final Border? border;
    switch (variant) {
      case AppCardVariant.plain:
        bg = colors.surface;
        border = null;
      case AppCardVariant.outlined:
        bg = colors.surface;
        border = Border.all(color: colors.border, width: 1);
      case AppCardVariant.accentEdge:
        bg = colors.surface;
        border = Border.all(color: colors.border, width: 1);
      case AppCardVariant.hero:
        bg = isDark ? colors.surfaceAlt : colors.brand.withValues(alpha: 0.06);
        border = Border.all(
          color: colors.brand.withValues(alpha: isDark ? 0.45 : 0.28),
          width: 1.2,
        );
    }

    Widget content = Padding(padding: padding, child: child);

    if (variant == AppCardVariant.accentEdge) {
      content = IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(width: 4, color: stripeColor),
            Expanded(child: content),
          ],
        ),
      );
    }

    if (onTap != null) {
      content = ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 48),
        child: content,
      );
    }

    final surface = Material(
      color: bg,
      borderRadius: radius,
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        borderRadius: radius,
        child: DecoratedBox(
          decoration: BoxDecoration(
            borderRadius: radius,
            border: border,
          ),
          child: content,
        ),
      ),
    );

    if (onTap != null) {
      return Semantics(
        button: true,
        label: semanticsLabel,
        child: PressableScale(child: surface),
      );
    }

    return Semantics(
      container: true,
      label: semanticsLabel,
      child: surface,
    );
  }
}
