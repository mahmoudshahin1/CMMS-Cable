import 'package:flutter/material.dart';

import '../../../../../core/design/components/components.dart';
import '../../../../../core/localization/app_strings.dart';

/// Sticky bottom action bar on the technician repair screen.
///
/// Built on [StickyActionBar] + [AppButton], preserving the protected keys
/// `Key('cwo_hs_complete_btn')` and `Key('cwo_pending_parts_btn')`.
class RepairActionBar extends StatelessWidget {
  final bool readyToComplete;
  final bool loading;

  /// Finished now, the repair would go without the voice note.
  final bool recording;

  /// Null when each trade finishes its own half instead.
  final VoidCallback? onCompletePressed;
  final VoidCallback? onPendingPartsPressed;
  final String? secondaryLabel;

  const RepairActionBar({
    super.key,
    required this.readyToComplete,
    this.loading = false,
    this.recording = false,
    required this.onCompletePressed,
    this.onPendingPartsPressed,
    this.secondaryLabel,
  });

  @override
  Widget build(BuildContext context) {
    final pendingParts = onPendingPartsPressed == null
        ? null
        : AppButton.outline(
              key: const Key('cwo_pending_parts_btn'),
              label:
                  secondaryLabel ?? context.tr('repair_pending_parts_bar_btn'),
              semanticsLabel:
                  secondaryLabel ?? context.tr('repair_pending_parts_btn'),
              icon: Icons.hourglass_bottom_rounded,
              large: true,
              expanded: true,
              fitLabel: true,
              onPressed: loading ? null : onPendingPartsPressed,
            );
    if (onCompletePressed == null) {
      return pendingParts == null
          ? const SizedBox.shrink()
          : StickyActionBar(primary: pendingParts);
    }
    return StickyActionBar(
      secondary: pendingParts,
      primary: Opacity(
        opacity: readyToComplete ? 1.0 : 0.72,
        child: AppButton.primary(
          key: const Key('cwo_hs_complete_btn'),
          label: recording
              ? (context.isArabic ? 'وقّف التسجيل الأول' : 'Stop the recording first')
              : context.tr('repair_finish_btn'),
          icon: Icons.check_circle_outline_rounded,
          loading: loading,
          large: true,
          expanded: true,
          fitLabel: true,
          onPressed: loading || recording ? null : onCompletePressed,
        ),
      ),
    );
  }
}
