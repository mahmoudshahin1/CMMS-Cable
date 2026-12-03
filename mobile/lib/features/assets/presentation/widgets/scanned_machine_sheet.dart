import 'package:flutter/material.dart';

import '../../../../core/localization/app_strings.dart';
import '../../../../core/widgets/c_kit.dart';
import '../../../../core/widgets/machine_status_style.dart';
import '../../domain/enums/department_type.dart';
import '../../domain/models/machine_model.dart';
import 'scanner/scanned_machine_actions.dart';
import 'scanner/scanned_machine_metrics_card.dart';

/// Concept C sheet opened upon scanning an asset QR code: machine identity,
/// status pill, three soft stat tiles and quick actions.
///
/// Use [ScannedMachineSheet.show] so the content gets the shared Concept C
/// sheet surface.
class ScannedMachineSheet extends StatelessWidget {
  final MachineModel machine;

  const ScannedMachineSheet({super.key, required this.machine});

  static Future<void> show(BuildContext context, MachineModel machine) {
    return showCSheet<void>(
      context: context,
      builder: (_) => ScannedMachineSheet(machine: machine),
    );
  }

  @override
  Widget build(BuildContext context) {
    final style = MachineStatusStyle.of(machine.status);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            CIconTile(
              icon: Icons.precision_manufacturing_rounded,
              color: style.color,
              size: 56,
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    machine.name,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: cTitleColor(context),
                      fontSize: 19,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    '${machine.code} · ${machine.department.localizedName(context.isArabic)}',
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
              label: context.tr(style.labelKey),
              color: style.color,
            ),
          ],
        ),
        const SizedBox(height: 16),
        ScannedMachineMetricsCard(machine: machine),
        const SizedBox(height: 16),
        ScannedMachineActions(machine: machine, closeSheetFirst: true),
      ],
    );
  }
}
