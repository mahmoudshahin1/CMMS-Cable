import 'package:flutter/material.dart';

import '../app_typography.dart';
import '../cmms_colors.dart';
import '../tokens.dart';
import 'app_surface.dart';
import 'iso_icon.dart';
import 'iso_lookup.dart';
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
    final effectiveTone = tone ?? colors.brand;
    final drawing = isoForIcon(icon);

    final words = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisAlignment: MainAxisAlignment.center,
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(children: [
          Expanded(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: AlignmentDirectional.centerStart,
              child: Text(
                value,
                maxLines: 1,
                style: AppText.title(context).copyWith(
                  color: effectiveTone,
                  fontSize: 24,
                  height: 1.15,
                  fontWeight: FontWeight.w800,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ),
          ),
          if (drawing != null) IsoIcon(drawing, tone: effectiveTone, size: 38),
        ]),
        const SizedBox(height: 2),
        Text(
          label,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: AppText.caption(context).copyWith(color: colors.inkMuted, fontWeight: FontWeight.w600, height: 1.25),
        ),
        if (subtitle != null && subtitle!.isNotEmpty)
          Text(
            subtitle!,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: AppText.caption(context).copyWith(color: effectiveTone, fontWeight: FontWeight.w600),
          ),
      ],
    );

    final tile = DecoratedBox(
      decoration: appSurface(context),
      child: Material(
        type: MaterialType.transparency,
        borderRadius: AppRadius.lgAll,
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          borderRadius: AppRadius.lgAll,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 56, minWidth: 48),
            child: Padding(
              padding: const EdgeInsetsDirectional.fromSTEB(AppSpace.sm, AppSpace.xs + 2, AppSpace.xs, AppSpace.xs + 2),
              child: words,
            ),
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
