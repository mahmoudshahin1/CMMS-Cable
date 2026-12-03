import 'package:flutter/material.dart';

import '../../../../../core/localization/app_strings.dart';
import '../../../../../core/theme/app_colors.dart';
import '../../../../../core/theme/c_palette.dart';
import '../../../../../core/widgets/c_kit.dart';

/// Sticky bottom action bar on the technician repair screen.
///
/// Renders the single completion button (`Key('cwo_hs_complete_btn')`) and
/// optional secondary action ("Waiting for parts").
class RepairActionBar extends StatelessWidget {
  final bool readyToComplete;
  final bool loading;
  final VoidCallback onCompletePressed;
  final VoidCallback? onPendingPartsPressed;
  final String? secondaryLabel;

  const RepairActionBar({
    super.key,
    required this.readyToComplete,
    this.loading = false,
    required this.onCompletePressed,
    this.onPendingPartsPressed,
    this.secondaryLabel,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: cCardColor(context),
        border: Border(
          top: BorderSide(
            color: context.isDarkMode
                ? AppColors.slateBorder
                : const Color(0xFFE2E8F0),
          ),
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.06),
            blurRadius: 12,
            offset: const Offset(0, -4),
          ),
        ],
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
          child: Row(
            children: [
              if (onPendingPartsPressed != null) ...[
                Expanded(
                  child: CSoftButton(
                    key: const Key('cwo_pending_parts_btn'),
                    label:
                        secondaryLabel ?? context.tr('repair_pending_parts_btn'),
                    icon: Icons.hourglass_bottom_rounded,
                    onPressed: loading ? null : onPendingPartsPressed,
                    height: 50,
                  ),
                ),
                const SizedBox(width: 10),
              ],
              Expanded(
                flex: 2,
                child: Opacity(
                  opacity: readyToComplete ? 1.0 : 0.65,
                  child: CGradientButton(
                    key: const Key('cwo_hs_complete_btn'),
                    label: context.tr('repair_finish_btn'),
                    icon: Icons.check_circle_outline_rounded,
                    loading: loading,
                    solidColor: readyToComplete
                        ? CPalette.done
                        : CPalette.textMuted,
                    height: 50,
                    onPressed: loading ? null : onCompletePressed,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
