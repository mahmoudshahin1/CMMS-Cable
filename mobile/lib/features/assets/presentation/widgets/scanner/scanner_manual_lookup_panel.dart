import 'package:flutter/material.dart';

import '../../../../../core/design/app_typography.dart';
import '../../../../../core/design/cmms_colors.dart';
import '../../../../../core/design/tokens.dart';
import '../../../../../core/localization/app_strings.dart';

/// Manual machine-code entry field paired with a 48dp search submit button.
class ScannerManualLookupPanel extends StatelessWidget {
  final TextEditingController manualInputController;
  final bool isProcessingCode;
  final ValueChanged<String> onCodeSubmitted;

  const ScannerManualLookupPanel({
    super.key,
    required this.manualInputController,
    required this.isProcessingCode,
    required this.onCodeSubmitted,
  });

  @override
  Widget build(BuildContext context) {
    final colors = CmmsColors.of(context);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Expanded(
          child: TextField(
            controller: manualInputController,
            textCapitalization: TextCapitalization.characters,
            textInputAction: TextInputAction.search,
            style: AppText.body(context).copyWith(
              color: colors.ink,
              fontWeight: FontWeight.w600,
            ),
            decoration: InputDecoration(
              hintText: context.tr('qs_manual_hint'),
              prefixIcon: Icon(
                Icons.qr_code_rounded,
                color: colors.inkMuted,
                size: 20,
              ),
            ),
            onSubmitted: onCodeSubmitted,
          ),
        ),
        const SizedBox(width: AppSpace.sm + 2),
        Semantics(
          button: true,
          label: context.tr('qs_manual_hint'),
          child: Material(
            color: colors.brand,
            borderRadius: AppRadius.mdAll,
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: isProcessingCode
                  ? null
                  : () => onCodeSubmitted(manualInputController.text),
              child: SizedBox(
                width: 48,
                height: 48,
                child: Center(
                  child: isProcessingCode
                      ? SizedBox(
                          width: 20,
                          height: 20,
                          child: CircularProgressIndicator(
                            strokeWidth: 2.2,
                            color: colors.onBrand,
                          ),
                        )
                      : Icon(
                          Icons.search_rounded,
                          color: colors.onBrand,
                          size: 22,
                        ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}
