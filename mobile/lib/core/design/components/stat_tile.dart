import 'package:flutter/material.dart';

import '../app_typography.dart';
import '../cmms_colors.dart';
import '../tokens.dart';

/// Unified KPI / metric tile.
///
/// Replaces the 7 separate stat-tile implementations across the app. When
/// [onTap] is provided, displays a directional chevron and guarantees a
/// minimum 48 dp touch target with semantic button metadata.
class StatTile extends StatelessWidget {
  final String label;
  final String value;
  final IconData icon;
  final Color? tone;
  final String? subtitle;
  final VoidCallback? onTap;
  final String? semanticsLabel;

  const StatTile({
    super.key,
    required this.label,
    required this.value,
    required this.icon,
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
      padding: const EdgeInsets.all(AppSpace.sm + 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Container(
                width: 32,
                height: 32,
                decoration: BoxDecoration(
                  color: badgeBg,
                  borderRadius: AppRadius.smAll,
                ),
                child: Icon(icon, size: AppIconSize.sm + 2, color: effectiveTone),
              ),
              const Spacer(),
              if (onTap != null)
                Icon(
                  Icons.chevron_right_rounded,
                  size: AppIconSize.md,
                  color: colors.inkMuted,
                ),
            ],
          ),
          const SizedBox(height: AppSpace.sm),
          Text(
            value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: AppText.title(context).copyWith(
              color: colors.ink,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
          const SizedBox(height: 2),
          Text(
            label,
            maxLines: 2,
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
      borderRadius: AppRadius.lgAll,
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        borderRadius: AppRadius.lgAll,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 48, minWidth: 48),
          child: DecoratedBox(
            decoration: BoxDecoration(
              borderRadius: AppRadius.lgAll,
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
      child: tile,
    );
  }
}
