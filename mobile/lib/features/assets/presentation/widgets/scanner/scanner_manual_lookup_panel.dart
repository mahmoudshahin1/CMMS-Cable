import 'package:flutter/material.dart';

import '../../../../../core/localization/app_strings.dart';
import '../../../../../core/theme/app_colors.dart';
import '../../../../../core/theme/c_palette.dart';
import '../../../../../core/widgets/c_kit.dart';

/// Pill-shaped manual code field with a round gradient search button.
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
    final dark = context.isDarkMode;
    return Row(
      children: [
        Expanded(
          child: Container(
            height: 52,
            decoration: BoxDecoration(
              color: cCardColor(context),
              borderRadius: BorderRadius.circular(30),
              boxShadow: dark ? null : CPalette.cardShadow,
            ),
            child: TextField(
              controller: manualInputController,
              textCapitalization: TextCapitalization.characters,
              textInputAction: TextInputAction.search,
              style: TextStyle(
                color: cTitleColor(context),
                fontSize: 14,
                fontWeight: FontWeight.w700,
              ),
              decoration: InputDecoration(
                hintText: context.tr('qs_manual_hint'),
                hintStyle: TextStyle(
                  color: cMutedColor(context),
                  fontSize: 13.5,
                ),
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: 20,
                  vertical: 15,
                ),
                border: InputBorder.none,
                enabledBorder: InputBorder.none,
                focusedBorder: InputBorder.none,
              ),
              onSubmitted: onCodeSubmitted,
            ),
          ),
        ),
        const SizedBox(width: 10),
        Container(
          width: 52,
          height: 52,
          decoration: BoxDecoration(
            gradient: CPalette.buttonGradient,
            shape: BoxShape.circle,
            boxShadow: [
              BoxShadow(
                color: CPalette.sky.withValues(alpha: 0.30),
                blurRadius: 14,
                offset: const Offset(0, 6),
              ),
            ],
          ),
          child: Material(
            color: Colors.transparent,
            shape: const CircleBorder(),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: () => onCodeSubmitted(manualInputController.text),
              child: Center(
                child: isProcessingCode
                    ? const SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(
                          strokeWidth: 2.2,
                          color: Colors.white,
                        ),
                      )
                    : const Icon(
                        Icons.search_rounded,
                        color: Colors.white,
                        size: 24,
                      ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}
