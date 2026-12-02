import 'package:flutter/material.dart';

import '../../../../../core/localization/app_strings.dart';
import '../../../../../core/widgets/c_kit.dart';
import '../../../../../core/widgets/machine_status_style.dart';
import '../../../domain/enums/department_type.dart';
import '../../../domain/models/machine_model.dart';

/// "Last scanned" card on the scanner screen: icon tile, machine name,
/// "department · status · last maintenance" and a status pill. Tapping it
/// reopens the machine sheet.
class ScannerLastScannedCard extends StatelessWidget {
  final MachineModel? machine;
  final VoidCallback? onTap;

  const ScannerLastScannedCard({super.key, this.machine, this.onTap});

  String _subtitle(BuildContext context, MachineModel m, String statusLabel) {
    final parts = <String>[
      m.department.localizedName(context.isArabic),
      statusLabel,
    ];
    final at = m.lastMaintenanceAt;
    if (at != null) {
      final days = DateTime.now().difference(at).inDays;
      parts.add(
        days <= 0
            ? context.tr('qs_maint_today')
            : context.trArgs('qs_maint_ago', {'n': '$days'}),
      );
    }
    return parts.join(' · ');
  }

  @override
  Widget build(BuildContext context) {
    final m = machine;
    if (m == null) {
      return CCard(
        radius: 22,
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 18),
        child: Row(
          children: [
            CIconTile(
              icon: Icons.qr_code_scanner_rounded,
              color: cMutedColor(context),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                context.tr('qs_no_scan_yet'),
                style: TextStyle(
                  color: cMutedColor(context),
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ],
        ),
      );
    }

    final style = MachineStatusStyle.of(m.status);
    final statusLabel = context.tr(style.labelKey);
    return CCard(
      radius: 22,
      onTap: onTap,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      child: Row(
        children: [
          CIconTile(
            icon: Icons.precision_manufacturing_rounded,
            color: style.color,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${m.name} · ${m.code}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: cTitleColor(context),
                    fontSize: 15,
                    fontWeight: FontWeight.w900,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  _subtitle(context, m, statusLabel),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: cMutedColor(context),
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          CStatusPill(label: statusLabel, color: style.color),
        ],
      ),
    );
  }
}
