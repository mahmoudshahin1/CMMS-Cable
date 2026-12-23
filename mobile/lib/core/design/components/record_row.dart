import 'package:flutter/material.dart';

import '../../utils/bidi_text.dart';
import '../app_typography.dart';
import '../cmms_colors.dart';
import '../tokens.dart';
import 'app_surface.dart';
import 'code_plate.dart';
import 'iso_icon.dart';
import 'motion.dart';

/// Compact scannable row for Work Orders, Machines, and Tickets.
///
/// Enforces fixed information positions (code/meta line → title → optional
/// subtitle/footer) in at most 3 visual lines and a ≥ 48 dp tap area. The
/// drawing at the start says what the record is about; [accentColor] paints it
/// (or the code plate, when there is no drawing).
class RecordRow extends StatelessWidget {
  final String title;
  final String? code;
  final String? subtitle;
  final Color? accentColor;
  final Widget? leading;

  /// The app's own drawing, shown when there is no [leading].
  final IsoIcons? icon;

  /// Colours the whole card, for a record whose state matters most (a machine).
  final Color? tint;
  final Widget? trailing;
  final List<Widget> badges;
  final Widget? footer;
  final VoidCallback? onTap;
  final String? semanticsLabel;
  final int titleMaxLines;

  /// Short muted text at the end of the first line (e.g. the record's age).
  /// Replaces the chevron.
  final String? meta;

  const RecordRow({
    super.key,
    required this.title,
    this.code,
    this.subtitle,
    this.accentColor,
    this.leading,
    this.icon,
    this.tint,
    this.trailing,
    this.badges = const [],
    this.footer,
    this.onTap,
    this.semanticsLabel,
    this.titleMaxLines = 2,
    this.meta,
  });

  @override
  Widget build(BuildContext context) {
    final colors = CmmsColors.of(context);

    final body = Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpace.sm,
        vertical: AppSpace.sm - 2,
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          if (leading != null) ...[
            leading!,
            const SizedBox(width: AppSpace.sm),
          ] else if (icon != null) ...[
            IsoIcon(icon!, tone: accentColor ?? tint ?? colors.brand, size: 46),
            const SizedBox(width: AppSpace.sm),
          ],
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                if (code != null && code!.isNotEmpty || badges.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 3),
                    child: Wrap(
                      spacing: AppSpace.xs,
                      runSpacing: AppSpace.xs,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        if (code != null && code!.isNotEmpty)
                          CodePlate(code!, color: icon == null && leading == null ? accentColor : null),
                        ...badges,
                      ],
                    ),
                  ),
                Text(
                  title,
                  maxLines: titleMaxLines,
                  overflow: TextOverflow.ellipsis,
                  textDirection: textDirectionFor(title),
                  style: AppText.heading(context)
                      .copyWith(color: colors.ink, fontSize: 14),
                ),
                if (subtitle != null && subtitle!.isNotEmpty) ...[
                  const SizedBox(height: 2),
                  Text(
                    subtitle!,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    textDirection: textDirectionFor(subtitle!),
                    style: AppText.caption(context).copyWith(
                      color: colors.inkMuted,
                    ),
                  ),
                ],
                if (footer != null) ...[
                  const SizedBox(height: AppSpace.xxs),
                  footer!,
                ],
              ],
            ),
          ),
          if (meta != null && trailing == null) ...[
            const SizedBox(width: AppSpace.xs),
            Text(
              meta!,
              maxLines: 1,
              style: AppText.caption(context).copyWith(
                color: colors.inkMuted,
                fontWeight: FontWeight.w600,
              ),
            ),
          ] else if (trailing != null) ...[
            const SizedBox(width: AppSpace.sm),
            trailing!,
          ] else if (onTap != null) ...[
            const SizedBox(width: AppSpace.xs),
            Icon(
              Icons.chevron_right_rounded,
              size: AppIconSize.md,
              color: colors.inkMuted,
            ),
          ],
        ],
      ),
    );

    final row = DecoratedBox(
      decoration: appSurface(context, tint: tint),
      child: Material(
        type: MaterialType.transparency,
        borderRadius: AppRadius.lgAll,
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          borderRadius: AppRadius.lgAll,
          child: ConstrainedBox(constraints: const BoxConstraints(minHeight: 56), child: body),
        ),
      ),
    );

    return Semantics(
      button: onTap != null,
      label: semanticsLabel ?? (code != null ? '$code $title' : title),
      child: PressableScale(enabled: onTap != null, child: row),
    );
  }
}
