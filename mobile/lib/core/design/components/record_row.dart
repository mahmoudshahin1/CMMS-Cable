import 'package:flutter/material.dart';

import '../../utils/bidi_text.dart';
import '../app_typography.dart';
import '../cmms_colors.dart';
import '../tokens.dart';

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
  });

  @override
  Widget build(BuildContext context) {
    final colors = CmmsColors.of(context);

    final body = Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpace.md,
        vertical: AppSpace.sm + 4,
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (leading != null) ...[
            leading!,
            const SizedBox(width: AppSpace.sm + 4),
          ],
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                if (code != null && code!.isNotEmpty || badges.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(bottom: AppSpace.xs),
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
                  style: AppText.heading(context).copyWith(color: colors.ink),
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
                  const SizedBox(height: AppSpace.xs + 2),
                  footer!,
                ],
              ],
            ),
          ),
          if (trailing != null) ...[
            const SizedBox(width: AppSpace.sm),
            trailing!,
          ] else if (onTap != null) ...[
            const SizedBox(width: AppSpace.xs),
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Icon(
                Icons.chevron_right_rounded,
                size: AppIconSize.md,
                color: colors.inkMuted,
              ),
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
      borderRadius: AppRadius.lgAll,
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        borderRadius: AppRadius.lgAll,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 48),
          child: DecoratedBox(
            decoration: BoxDecoration(
              borderRadius: AppRadius.lgAll,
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
      child: row,
    );
  }
}
