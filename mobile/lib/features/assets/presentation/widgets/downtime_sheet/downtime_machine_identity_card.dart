import 'package:flutter/material.dart';

import '../../../../../core/localization/app_strings.dart';
import '../../../../../core/theme/c_palette.dart';
import '../../../../../core/widgets/c_kit.dart';
import '../../../domain/models/machine_model.dart';

/// Header of the downtime sheet: red alert icon, title + machine, and the
/// "starts now" pill.
class DowntimeMachineIdentityCard extends StatelessWidget {
  final MachineModel machine;

  const DowntimeMachineIdentityCard({
    super.key,
    required this.machine,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        const Icon(
          Icons.warning_amber_rounded,
          color: CPalette.critical,
          size: 30,
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                context.tr('ds_title'),
                style: TextStyle(
                  color: cTitleColor(context),
                  fontSize: 19,
                  fontWeight: FontWeight.w900,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                '${machine.name} · ${machine.code}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: cMutedColor(context),
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(width: 8),
        CStatusPill(
          label: context.tr('ds_starts_now'),
          color: CPalette.critical,
        ),
      ],
    );
  }
}
