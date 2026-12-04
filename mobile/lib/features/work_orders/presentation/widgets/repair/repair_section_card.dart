import 'package:flutter/material.dart';

import '../../../../../core/design/app_typography.dart';
import '../../../../../core/design/cmms_colors.dart';
import '../../../../../core/design/components/components.dart';
import '../../../../../core/design/tokens.dart';

/// Collapsible numbered accordion section used on the Work Order Detail screen.
class RepairSectionCard extends StatefulWidget {
  final int number;
  final String title;
  final bool isComplete;
  final bool initiallyExpanded;
  final Widget? trailing;
  final Widget child;

  const RepairSectionCard({
    super.key,
    required this.number,
    required this.title,
    this.isComplete = false,
    this.initiallyExpanded = true,
    this.trailing,
    required this.child,
  });

  @override
  State<RepairSectionCard> createState() => _RepairSectionCardState();
}

class _RepairSectionCardState extends State<RepairSectionCard> {
  late bool _expanded;

  @override
  void initState() {
    super.initState();
    _expanded = widget.initiallyExpanded;
  }

  @override
  Widget build(BuildContext context) {
    final colors = CmmsColors.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final badgeBg = widget.isComplete
        ? colors.success.withValues(alpha: isDark ? 0.22 : 0.14)
        : colors.brand.withValues(alpha: isDark ? 0.22 : 0.12);
    final badgeFg = widget.isComplete ? colors.success : colors.brand;

    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpace.sm + 2),
      child: AppCard(
        padding: EdgeInsets.zero,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Semantics(
              button: true,
              label: widget.title,
              child: InkWell(
                onTap: () => setState(() => _expanded = !_expanded),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 52),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: AppSpace.md,
                      vertical: AppSpace.sm + 2,
                    ),
                    child: Row(
                      children: [
                        Container(
                          width: 28,
                          height: 28,
                          decoration: BoxDecoration(
                            color: badgeBg,
                            shape: BoxShape.circle,
                          ),
                          alignment: Alignment.center,
                          child: widget.isComplete
                              ? Icon(
                                  Icons.check_rounded,
                                  size: AppIconSize.sm,
                                  color: colors.success,
                                )
                              : Text(
                                  '${widget.number}',
                                  style: AppText.caption(context).copyWith(
                                    color: badgeFg,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                        ),
                        const SizedBox(width: AppSpace.sm + 2),
                        Expanded(
                          child: Text(
                            widget.title,
                            style: AppText.heading(context)
                                .copyWith(color: colors.ink),
                          ),
                        ),
                        if (widget.trailing != null) ...[
                          widget.trailing!,
                          const SizedBox(width: AppSpace.xs),
                        ],
                        Icon(
                          _expanded
                              ? Icons.keyboard_arrow_up_rounded
                              : Icons.keyboard_arrow_down_rounded,
                          color: colors.inkMuted,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
            if (_expanded) ...[
              Divider(height: 1, color: colors.border),
              Padding(
                padding: const EdgeInsets.all(AppSpace.md),
                child: widget.child,
              ),
            ],
          ],
        ),
      ),
    );
  }
}
