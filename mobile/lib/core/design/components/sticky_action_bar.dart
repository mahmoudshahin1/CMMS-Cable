import 'package:flutter/material.dart';

import '../cmms_colors.dart';
import '../tokens.dart';

/// Pinned bottom action bar placed in the thumb zone on task and form screens.
///
/// Holds a single [primary] action and an optional [secondary] action, with
/// hairline top border and bottom safe-area inset.
class StickyActionBar extends StatelessWidget {
  final Widget primary;
  final Widget? secondary;
  final Widget? caption;

  const StickyActionBar({
    super.key,
    required this.primary,
    this.secondary,
    this.caption,
  });

  @override
  Widget build(BuildContext context) {
    final colors = CmmsColors.of(context);

    return Material(
      color: colors.surface,
      elevation: AppElevation.none,
      child: DecoratedBox(
        decoration: BoxDecoration(
          border: Border(top: BorderSide(color: colors.border)),
        ),
        child: SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(
              AppSpace.md,
              AppSpace.sm + 4,
              AppSpace.md,
              AppSpace.sm + 4,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (caption != null) ...[
                  caption!,
                  const SizedBox(height: AppSpace.xs + 2),
                ],
                if (secondary != null)
                  Row(
                    children: [
                      Expanded(flex: 2, child: secondary!),
                      const SizedBox(width: AppSpace.sm + 4),
                      Expanded(flex: 3, child: primary),
                    ],
                  )
                else
                  primary,
              ],
            ),
          ),
        ),
      ),
    );
  }
}
