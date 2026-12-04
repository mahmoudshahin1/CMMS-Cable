import 'package:flutter/material.dart';

import '../../../../../core/design/cmms_colors.dart';
import '../../../../../core/design/components/components.dart';
import '../../../../../core/design/tokens.dart';
import '../../../../../core/localization/app_strings.dart';

/// About card: app version, offline database status, and company info.
class SystemInfoCard extends StatelessWidget {
  const SystemInfoCard({super.key});

  @override
  Widget build(BuildContext context) {
    final colors = CmmsColors.of(context);
    return AppCard(
      padding: const EdgeInsets.all(AppSpace.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          KeyValueRow(
            icon: Icons.info_outline_rounded,
            label: context.tr('c_settings_version'),
            value: 'v2.4.0 (Enterprise)',
            showDivider: true,
          ),
          KeyValueRow(
            icon: Icons.offline_pin_rounded,
            label: context.isArabic ? 'التخزين المحلي' : 'Offline Cache',
            value: context.tr('hive_db_active'),
            valueColor: colors.success,
            showDivider: true,
          ),
          KeyValueRow(
            icon: Icons.business_rounded,
            label: context.isArabic ? 'المنشأة' : 'Plant',
            value: context.tr('company_label'),
          ),
        ],
      ),
    );
  }
}
