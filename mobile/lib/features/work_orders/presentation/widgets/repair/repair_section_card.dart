import 'package:flutter/material.dart';

import '../../../../../core/theme/app_colors.dart';
import '../../../../../core/theme/c_palette.dart';
import '../../../../../core/widgets/c_kit.dart';

/// Collapsible numbered section card used on the redesigned repair screen.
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
    final dark = context.isDarkMode;
    final bgColor = widget.isComplete
        ? CPalette.done.withValues(alpha: dark ? 0.22 : 0.14)
        : (dark
              ? CPalette.sky.withValues(alpha: 0.20)
              : CPalette.blue.withValues(alpha: 0.14));
    final fgColor = widget.isComplete
        ? CPalette.done
        : (dark ? Colors.white : CPalette.blue);
    return CCard(
      padding: EdgeInsets.zero,
      margin: const EdgeInsets.only(bottom: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          InkWell(
            onTap: () => setState(() => _expanded = !_expanded),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 14, 14),
              child: Row(
                children: [
                  Container(
                    width: 28,
                    height: 28,
                    decoration: BoxDecoration(
                      color: bgColor,
                      shape: BoxShape.circle,
                    ),
                    alignment: Alignment.center,
                    child: widget.isComplete
                        ? const Icon(
                            Icons.check_rounded,
                            size: 16,
                            color: CPalette.done,
                          )
                        : Text(
                            '${widget.number}',
                            style: TextStyle(
                              color: fgColor,
                              fontSize: 13,
                              fontWeight: FontWeight.w900,
                            ),
                          ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      widget.title,
                      style: TextStyle(
                        color: cTitleColor(context),
                        fontSize: 15,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                  ),
                  if (widget.trailing != null) ...[
                    widget.trailing!,
                    const SizedBox(width: 6),
                  ],
                  Icon(
                    _expanded
                        ? Icons.keyboard_arrow_up_rounded
                        : Icons.keyboard_arrow_down_rounded,
                    color: cMutedColor(context),
                  ),
                ],
              ),
            ),
          ),
          if (_expanded)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
              child: widget.child,
            ),
        ],
      ),
    );
  }
}
