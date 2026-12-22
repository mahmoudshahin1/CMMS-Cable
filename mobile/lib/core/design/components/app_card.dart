import 'package:flutter/material.dart';

import '../cmms_colors.dart';
import '../tokens.dart';
import 'app_surface.dart';
import 'motion.dart';

/// Surface styles for [AppCard].
enum AppCardVariant {
  /// Solid surface with no border and subtle elevation 0.
  plain,

  /// The lifted sheet (default).
  outlined,

  /// Outlined surface with a 4 dp logical-start status/accent stripe.
  accentEdge,

  /// High-emphasis hero card tinted with the brand surface.
  hero,
}

/// Unified container for grouping a record or form section.
///
/// A sheet lifted slightly off the page ([appSurface]); cards are not stacked
/// in cards. Interactive cards guarantee a minimum 48 dp height and expose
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
    this.borderRadius = AppRadius.lg,
  });

  @override
  Widget build(BuildContext context) {
    final colors = CmmsColors.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final radius = BorderRadius.circular(borderRadius);
    final stripeColor = accentColor ?? colors.brand;

    final hero = variant == AppCardVariant.hero;
    final decoration = variant == AppCardVariant.plain
        ? BoxDecoration(color: colors.surface, borderRadius: radius)
        : appSurface(
            context,
            radius: borderRadius,
            color: hero ? (isDark ? colors.surfaceAlt : Color.lerp(colors.surface, colors.brand, 0.05)) : null,
            outline: hero ? colors.brand.withValues(alpha: isDark ? 0.45 : 0.35) : null,
          );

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

    final surface = DecoratedBox(
      decoration: decoration,
      child: Material(
        type: MaterialType.transparency,
        borderRadius: radius,
        clipBehavior: Clip.antiAlias,
        child: InkWell(onTap: onTap, borderRadius: radius, child: content),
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
