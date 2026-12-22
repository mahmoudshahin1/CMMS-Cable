import 'package:flutter/material.dart';

import '../app_typography.dart';
import '../cmms_colors.dart';
import '../tokens.dart';
import 'motion.dart';

/// Unified KPI / metric tile.
///
/// Replaces the 7 separate stat-tile implementations across the app. When
/// [onTap] is provided, displays a directional chevron and guarantees a
/// minimum 48 dp touch target with semantic button metadata.
class StatTile extends StatelessWidget {
  final String label;
  final String value;

  /// Without an icon the number itself takes the tone; fits four in a row.
  final IconData? icon;
  final Color? tone;
  final String? subtitle;
  final VoidCallback? onTap;
  final String? semanticsLabel;

  const StatTile({
    super.key,
    required this.label,
    required this.value,
    this.icon,
    this.tone,
    this.subtitle,
    this.onTap,
    this.semanticsLabel,
  });

  @override
  Widget build(BuildContext context) {
    final colors = CmmsColors.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final effectiveTone = tone ?? colors.brand;
    final badgeBg = effectiveTone.withValues(alpha: isDark ? 0.22 : 0.12);

    final body = Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpace.sm - 2,
        vertical: AppSpace.xs + 2,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              if (icon != null) ...[
                Container(
                width: 28,
                height: 28,
                decoration: BoxDecoration(
                  color: badgeBg,
                  borderRadius: AppRadius.smAll,
                ),
                child: Icon(icon, size: AppIconSize.sm, color: effectiveTone),
                ),
                const SizedBox(width: AppSpace.xs),
              ],
              Expanded(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: AlignmentDirectional.centerStart,
                  child: Text(
                    value,
                    maxLines: 1,
                    style: AppText.title(context).copyWith(
                      color: icon == null ? effectiveTone : colors.ink,
                      height: 1.2,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ),
              ),
              if (onTap != null && icon != null)
                Icon(
                  Icons.chevron_right_rounded,
                  size: AppIconSize.sm,
                  color: colors.inkMuted,
                ),
            ],
          ),
          const SizedBox(height: AppSpace.xxs),
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: AppText.caption(context).copyWith(color: colors.inkMuted),
          ),
          if (subtitle != null && subtitle!.isNotEmpty) ...[
            const SizedBox(height: 2),
            Text(
              subtitle!,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: AppText.caption(context).copyWith(
                color: effectiveTone,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ],
      ),
    );

    final tile = Material(
      color: colors.surface,
      borderRadius: AppRadius.mdAll,
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        borderRadius: AppRadius.mdAll,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 48, minWidth: 48),
          child: DecoratedBox(
            decoration: BoxDecoration(
              borderRadius: AppRadius.mdAll,
              border: Border.all(color: colors.border),
            ),
            child: body,
          ),
        ),
      ),
    );

    return Semantics(
      button: onTap != null,
      label: semanticsLabel ?? '$label: $value',
      child: PressableScale(enabled: onTap != null, child: tile),
    );
  }
}
