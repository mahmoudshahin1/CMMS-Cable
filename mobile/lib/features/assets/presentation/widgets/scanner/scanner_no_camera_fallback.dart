import 'package:flutter/material.dart';

import '../../../../../core/design/app_typography.dart';
import '../../../../../core/design/cmms_colors.dart';
import '../../../../../core/design/tokens.dart';
import '../../../../../core/localization/app_strings.dart';

/// Fallback placeholder when camera hardware is unavailable (desktop, web,
/// emulator). Designed to sit inside the dark camera card.
class ScannerNoCameraFallback extends StatelessWidget {
  const ScannerNoCameraFallback({super.key});

  @override
  Widget build(BuildContext context) {
    final accent = CmmsColors.dark.brand;
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpace.xl,
          vertical: AppSpace.lg,
        ),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Container(
              padding: const EdgeInsets.all(AppSpace.md),
              decoration: BoxDecoration(
                color: accent.withValues(alpha: 0.16),
                shape: BoxShape.circle,
              ),
              child: Icon(
                Icons.qr_code_scanner_rounded,
                size: 40,
                color: accent,
              ),
            ),
            const SizedBox(height: AppSpace.sm + 4),
            Text(
              context.tr('industrial_scanner_ready'),
              textAlign: TextAlign.center,
              style: AppText.heading(context).copyWith(color: Colors.white),
            ),
            const SizedBox(height: AppSpace.xs),
            Text(
              context.tr('scanner_instruction'),
              textAlign: TextAlign.center,
              style: AppText.caption(context).copyWith(
                color: Colors.white.withValues(alpha: 0.7),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
