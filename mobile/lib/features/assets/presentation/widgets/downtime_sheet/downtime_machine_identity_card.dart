import 'package:flutter/material.dart';

import '../../../../../core/design/app_typography.dart';
import '../../../../../core/design/cmms_colors.dart';
import '../../../../../core/design/tokens.dart';
import '../../../../../core/localization/app_strings.dart';
import '../../../domain/models/machine_model.dart';

/// Compact live-timer notice inside the downtime sheet body.
class DowntimeMachineIdentityCard extends StatelessWidget {
  final MachineModel machine;

  const DowntimeMachineIdentityCard({
    super.key,
    required this.machine,
  });

  @override
  Widget build(BuildContext context) {
    final colors = CmmsColors.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpace.sm + 4,
        vertical: AppSpace.sm + 2,
      ),
      decoration: BoxDecoration(
        color: colors.danger.withValues(alpha: 0.08),
        borderRadius: AppRadius.mdAll,
        border: Border.all(color: colors.danger.withValues(alpha: 0.25)),
      ),
      child: Row(
        children: [
          Icon(
            Icons.warning_amber_rounded,
            color: colors.danger,
            size: 20,
          ),
          const SizedBox(width: AppSpace.sm),
          Expanded(
            child: Text(
              '${machine.code} · ${context.tr('ds_starts_now')}',
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: AppText.label(context).copyWith(color: colors.danger),
            ),
          ),
        ],
      ),
    );
  }
}
