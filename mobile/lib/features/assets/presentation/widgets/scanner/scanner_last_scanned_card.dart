import 'package:flutter/material.dart';

import '../../../../../core/design/app_typography.dart';
import '../../../../../core/design/cmms_colors.dart';
import '../../../../../core/design/components/components.dart';
import '../../../../../core/design/status_styles.dart' as ds;
import '../../../../../core/design/tokens.dart';
import '../../../../../core/localization/app_strings.dart';
import '../../../../../core/utils/bidi_text.dart';
import '../../../domain/enums/department_type.dart';
import '../../../domain/models/machine_model.dart';

/// "Last scanned" summary card on the scanner screen.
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
    final colors = CmmsColors.of(context);
    final m = machine;
    if (m == null) {
      return AppCard(
        padding: const EdgeInsets.all(AppSpace.md),
        child: Row(
          children: [
            Icon(
              Icons.qr_code_scanner_rounded,
              color: colors.inkMuted,
              size: 22,
            ),
            const SizedBox(width: AppSpace.sm + 4),
            Expanded(
              child: Text(
                context.tr('qs_no_scan_yet'),
                style: AppText.body(context).copyWith(color: colors.inkMuted),
              ),
            ),
          ],
        ),
      );
    }

    final style = ds.MachineStatusStyle.of(
      m.status,
      brightness: Theme.of(context).brightness,
    );
    final statusLabel = context.tr(style.labelKey);

    return AppCard(
      variant: AppCardVariant.accentEdge,
      accentColor: style.fg,
      onTap: onTap,
      padding: const EdgeInsets.all(AppSpace.md),
      child: Row(
        children: [
          Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(
              color: style.bg,
              borderRadius: AppRadius.mdAll,
            ),
            child: Icon(
              Icons.precision_manufacturing_rounded,
              color: style.fg,
              size: 20,
            ),
          ),
          const SizedBox(width: AppSpace.sm + 4),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${m.name} · ${m.code}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textDirection: textDirectionFor(m.name),
                  style: AppText.heading(context).copyWith(color: colors.ink),
                ),
                const SizedBox(height: 2),
                Text(
                  _subtitle(context, m, statusLabel),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: AppText.caption(context)
                      .copyWith(color: colors.inkMuted),
                ),
              ],
            ),
          ),
          const SizedBox(width: AppSpace.sm),
          StatusChip.machine(context, m.status),
        ],
      ),
    );
  }
}
