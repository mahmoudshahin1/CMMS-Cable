import 'package:flutter/material.dart';

import '../../../../../core/localization/app_strings.dart';
import '../../../../../core/theme/app_colors.dart';
import '../../../../../core/widgets/c_kit.dart';

/// Version card: app version, offline database state and company line.
class SystemInfoCard extends StatelessWidget {
  const SystemInfoCard({super.key});

  @override
  Widget build(BuildContext context) {
    final muted = cMutedColor(context);
    return CCard(
      radius: 22,
      padding: const EdgeInsets.fromLTRB(18, 14, 18, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  '${context.tr('c_settings_version')} v2.4.0 (Enterprise)',
                  style: TextStyle(
                    color: muted,
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              const Icon(
                Icons.offline_pin_rounded,
                color: AppColors.runningEmerald,
                size: 15,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  context.tr('hive_db_active'),
                  style: TextStyle(color: muted, fontSize: 11.5),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Row(
            children: [
              Icon(Icons.business_rounded, color: muted, size: 15),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  context.tr('company_label'),
                  style: TextStyle(color: muted, fontSize: 11.5),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
