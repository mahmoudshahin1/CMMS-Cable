import 'package:flutter/material.dart';

import '../app_typography.dart';
import '../cmms_colors.dart';
import '../tokens.dart';
import 'motion.dart';

/// Small selectable tile (icon over label) for picking one of a few options,
/// e.g. mechanical / electrical / both. Put several inside a [Row] with
/// [Expanded].
class ChoiceTile extends StatelessWidget {
  final IconData icon;
  final String label;
  final bool selected;
  final bool hasError;
  final VoidCallback? onTap;

  const ChoiceTile({
    super.key,
    required this.icon,
    required this.label,
    required this.selected,
    this.hasError = false,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final colors = CmmsColors.of(context);
    final fg = selected ? colors.onBrand : colors.ink;
    final border = selected
        ? colors.brand
        : (hasError ? colors.danger : colors.border);
    return Semantics(
      button: true,
      selected: selected,
      child: PressableScale(
        enabled: onTap != null,
        child: InkWell(
          onTap: onTap,
          borderRadius: AppRadius.mdAll,
          child: AnimatedContainer(
            duration: AppDurations.fast,
            constraints: const BoxConstraints(minHeight: 68),
            padding: const EdgeInsets.symmetric(
              vertical: AppSpace.xs,
              horizontal: AppSpace.xxs,
            ),
            decoration: BoxDecoration(
              color: selected ? colors.brand : colors.surface,
              borderRadius: AppRadius.mdAll,
              border: Border.all(color: border, width: 1.5),
            ),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(icon, size: 24, color: fg),
                const SizedBox(height: AppSpace.xxs),
                Text(
                  label,
                  maxLines: 2,
                  textAlign: TextAlign.center,
                  overflow: TextOverflow.ellipsis,
                  style: AppText.label(context, color: fg)
                      .copyWith(fontWeight: FontWeight.w700),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
