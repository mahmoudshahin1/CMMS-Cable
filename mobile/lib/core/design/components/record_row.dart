import 'package:flutter/material.dart';

import '../../utils/bidi_text.dart';
import '../app_typography.dart';
import '../cmms_colors.dart';
import '../tokens.dart';
import 'motion.dart';

/// Compact scannable row for Work Orders, Machines, and Tickets.
///
/// Enforces fixed information positions (code/meta line → title → optional
/// subtitle/footer) in at most 3 visual lines, with an optional logical-start
/// accent stripe and ≥ 48 dp tap area.
class RecordRow extends StatelessWidget {
  final String title;
  final String? code;
  final String? subtitle;
  final Color? accentColor;
  final Widget? leading;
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
        vertical: AppSpace.xs + 1,
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          if (leading != null) ...[
            leading!,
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
                          Text(
                            code!,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: AppText.caption(context).copyWith(
                              color: colors.inkMuted,
                              fontWeight: FontWeight.w700,
                              fontFeatures: const [
                                FontFeature.tabularFigures(),
                              ],
                            ),
                          ),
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

    Widget content = body;
    if (accentColor != null) {
      content = IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(width: 4, color: accentColor),
            Expanded(child: body),
          ],
        ),
      );
    }

    final row = Material(
      color: colors.surface,
      borderRadius: AppRadius.mdAll,
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        borderRadius: AppRadius.mdAll,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 48),
          child: DecoratedBox(
            decoration: BoxDecoration(
              borderRadius: AppRadius.mdAll,
              border: Border.all(color: colors.border),
            ),
            child: content,
          ),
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
