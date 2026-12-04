import 'package:flutter/material.dart';

import '../../../features/work_orders/domain/enums/priority.dart';
import '../../localization/app_strings.dart';
import '../app_typography.dart';
import '../status_styles.dart';
import '../tokens.dart';

/// Compact priority pill backed by [PriorityStyle].
class PriorityChip extends StatelessWidget {
  final Priority priority;
  final String? label;
  final bool compact;

  const PriorityChip({
    super.key,
    required this.priority,
    this.label,
    this.compact = false,
  });

  @override
  Widget build(BuildContext context) {
    final style = PriorityStyle.of(
      priority,
      brightness: Theme.of(context).brightness,
    );
    final text = label ?? context.tr(style.labelKey);

    return Semantics(
      label: text,
      child: Container(
        padding: EdgeInsets.symmetric(
          horizontal: compact ? AppSpace.xs + 2 : AppSpace.sm,
          vertical: compact ? 3 : AppSpace.xs,
        ),
        decoration: BoxDecoration(
          color: style.bg,
          borderRadius: AppRadius.pillAll,
          border: Border.all(color: style.fg.withValues(alpha: 0.28)),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              style.icon,
              size: compact ? 13 : AppIconSize.sm - 1,
              color: style.fg,
            ),
            const SizedBox(width: AppSpace.xs),
            Flexible(
              child: Text(
                text,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AppText.caption(context).copyWith(
                  color: style.fg,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
