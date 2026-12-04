import 'package:flutter/material.dart';

import '../app_typography.dart';
import '../cmms_colors.dart';
import '../tokens.dart';

/// Structured label/value metadata row for detail screens and sheets.
class KeyValueRow extends StatelessWidget {
  final String label;
  final String value;
  final IconData? icon;
  final Color? valueColor;
  final Widget? trailing;
  final bool showDivider;

  const KeyValueRow({
    super.key,
    required this.label,
    required this.value,
    this.icon,
    this.valueColor,
    this.trailing,
    this.showDivider = false,
  });

  @override
  Widget build(BuildContext context) {
    final colors = CmmsColors.of(context);

    final row = Padding(
      padding: const EdgeInsets.symmetric(vertical: AppSpace.xs + 2),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (icon != null) ...[
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Icon(icon, size: AppIconSize.sm, color: colors.inkMuted),
            ),
            const SizedBox(width: AppSpace.sm),
          ],
          Expanded(
            flex: 2,
            child: Text(
              label,
              style: AppText.label(context).copyWith(color: colors.inkMuted),
            ),
          ),
          const SizedBox(width: AppSpace.sm),
          Expanded(
            flex: 3,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.end,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Flexible(
                  child: Text(
                    value,
                    textAlign: TextAlign.end,
                    style: AppText.body(context).copyWith(
                      color: valueColor ?? colors.ink,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                if (trailing != null) ...[
                  const SizedBox(width: AppSpace.xs),
                  trailing!,
                ],
              ],
            ),
          ),
        ],
      ),
    );

    return Semantics(
      label: '$label: $value',
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          row,
          if (showDivider) Divider(height: 1, color: colors.border),
        ],
      ),
    );
  }
}
