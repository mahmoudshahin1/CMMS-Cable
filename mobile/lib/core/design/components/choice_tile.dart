import 'package:flutter/material.dart';

import '../app_typography.dart';
import '../cmms_colors.dart';
import '../tokens.dart';
import 'app_surface.dart';
import 'iso_icon.dart';
import 'iso_lookup.dart';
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
    final drawing = isoForIcon(icon);
    return Semantics(
      button: true,
      selected: selected,
      child: PressableScale(
        enabled: onTap != null,
        child: InkWell(
          onTap: onTap,
          borderRadius: AppRadius.lgAll,
          child: AnimatedContainer(
            duration: AppDurations.fast,
            constraints: const BoxConstraints(minHeight: 68),
            padding: const EdgeInsets.symmetric(
              vertical: AppSpace.xs,
              horizontal: AppSpace.xxs,
            ),
            decoration: appSurface(
              context,
              color: selected ? Color.lerp(colors.surface, colors.brand, 0.08) : null,
              outline: selected ? colors.brand : (hasError ? colors.danger : colors.border),
            ),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              mainAxisSize: MainAxisSize.min,
              children: [
                if (drawing != null)
                  IsoIcon(drawing, tone: selected ? colors.brand : colors.inkMuted, size: 42)
                else
                  Icon(icon, size: 26, color: selected ? colors.brand : colors.inkMuted),
                const SizedBox(height: AppSpace.xxs),
                Text(
                  label,
                  maxLines: 2,
                  textAlign: TextAlign.center,
                  overflow: TextOverflow.ellipsis,
                  style: AppText.label(context, color: selected ? colors.brand : colors.ink)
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
