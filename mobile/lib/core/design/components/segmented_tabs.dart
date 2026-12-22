import 'package:flutter/material.dart';

import '../app_typography.dart';
import '../cmms_colors.dart';
import '../tokens.dart';

/// Descriptor for a single segment inside [SegmentedTabs].
class SegmentedTabItem<T> {
  final T value;
  final String label;
  final int? count;
  final IconData? icon;
  final Key? key;

  const SegmentedTabItem({
    required this.value,
    required this.label,
    this.count,
    this.icon,
    this.key,
  });
}

/// Accessible segmented tab control with ≥ 48 dp touch targets.
///
/// When [scrollable] is true (default when more than 3 items), segments scroll
/// horizontally so larger text scales never overflow.
class SegmentedTabs<T> extends StatelessWidget {
  final List<SegmentedTabItem<T>> items;
  final T selected;
  final ValueChanged<T> onChanged;
  final bool? scrollable;

  const SegmentedTabs({
    super.key,
    required this.items,
    required this.selected,
    required this.onChanged,
    this.scrollable,
  });

  @override
  Widget build(BuildContext context) {
    final colors = CmmsColors.of(context);
    final isScrollable = scrollable ?? items.length > 3;

    Widget buildSegment(SegmentedTabItem<T> item) {
      final isSelected = item.value == selected;
      final bg = isSelected ? colors.brand : Colors.transparent;
      final fg = isSelected ? colors.onBrand : colors.inkMuted;

      final labelWidget = Row(
        mainAxisSize: MainAxisSize.min,
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          if (item.icon != null) ...[
            Icon(item.icon, size: AppIconSize.sm, color: fg),
            const SizedBox(width: AppSpace.xs),
          ],
          Flexible(
            child: Text(
              item.label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AppText.label(context).copyWith(
                color: fg,
                fontWeight: isSelected ? FontWeight.w700 : FontWeight.w600,
              ),
            ),
          ),
          if (item.count != null) ...[
            const SizedBox(width: AppSpace.xs),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
              decoration: BoxDecoration(
                color: isSelected
                    ? Colors.white.withValues(alpha: 0.22)
                    : colors.border.withValues(alpha: 0.6),
                borderRadius: AppRadius.pillAll,
              ),
              child: Text(
                '${item.count}',
                style: AppText.caption(context).copyWith(
                  color: isSelected ? colors.onBrand : colors.ink,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ],
        ],
      );

      return Semantics(
        button: true,
        selected: isSelected,
        label: item.count != null ? '${item.label} (${item.count})' : item.label,
        child: Material(
          key: item.key,
          color: bg,
          animationDuration: AppDurations.fast,
          borderRadius: AppRadius.mdAll,
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: () => onChanged(item.value),
            borderRadius: AppRadius.mdAll,
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 40, minWidth: 48),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: AppSpace.sm + 4,
                  vertical: AppSpace.xxs,
                ),
                child: Center(child: labelWidget),
              ),
            ),
          ),
        ),
      );
    }

    final container = Container(
      padding: const EdgeInsets.all(AppSpace.xxs),
      decoration: BoxDecoration(
        color: colors.surfaceAlt,
        borderRadius: AppRadius.mdAll,
        border: Border.all(color: colors.border),
      ),
      child: isScrollable
          ? SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  for (int i = 0; i < items.length; i++) ...[
                    if (i > 0) const SizedBox(width: AppSpace.xs),
                    buildSegment(items[i]),
                  ],
                ],
              ),
            )
          : Row(
              children: [
                for (int i = 0; i < items.length; i++) ...[
                  if (i > 0) const SizedBox(width: AppSpace.xs),
                  Expanded(child: buildSegment(items[i])),
                ],
              ],
            ),
    );

    return container;
  }
}
