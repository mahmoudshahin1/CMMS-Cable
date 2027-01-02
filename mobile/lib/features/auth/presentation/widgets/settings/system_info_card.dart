import 'package:flutter/material.dart';

import '../../../../../core/design/cmms_colors.dart';
import '../../../../../core/design/components/components.dart';
import '../../../../../core/design/tokens.dart';
import '../../../../../core/localization/app_strings.dart';
import '../../../../update/app_release.dart';
import '../../../../update/app_update.dart';
import 'settings_row.dart';

/// About card: app version and its update, offline database status, and company info.
class SystemInfoCard extends StatefulWidget {
  final AppUpdate? update;
  const SystemInfoCard({super.key, this.update});

  @override
  State<SystemInfoCard> createState() => _SystemInfoCardState();
}

class _SystemInfoCardState extends State<SystemInfoCard> {
  late final AppUpdate _update = widget.update ?? AppUpdate.instance;
  bool _looking = false;
  String? _said;

  Future<void> _look(bool ar) async {
    if (_looking) return;
    setState(() => (_looking = true, _said = null));
    String? said;
    try {
      await _update.look();
      if (_update.release == null) said = ar ? 'عندك آخر نسخة.' : 'You have the latest version.';
      _update.show();
    } catch (_) {
      said = ar ? 'مفيش اتصال بالسيرفر دلوقتي.' : 'The server cannot be reached now.';
    }
    if (mounted) setState(() => (_looking = false, _said = said));
  }

  @override
  Widget build(BuildContext context) {
    final colors = CmmsColors.of(context);
    final ar = context.isArabic;
    return AppCard(
      padding: const EdgeInsets.all(AppSpace.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          KeyValueRow(
            icon: Icons.info_outline_rounded,
            label: context.tr('c_settings_version'),
            value: '$kAppVersion ($kAppBuild)',
            showDivider: true,
          ),
          ListenableBuilder(
            listenable: _update,
            builder: (context, _) {
              final release = _update.release;
              return SettingsRow(
                key: const Key('settings_update'),
                icon: Icons.system_update_rounded,
                title: release == null
                    ? (ar ? 'دوّر على تحديث' : 'Look for an update')
                    : (ar ? 'تحديث التطبيق لنسخة ${release.version}' : 'Update the app to ${release.version}'),
                subtitle: _looking ? (ar ? 'بنسأل السيرفر...' : 'Asking the server...') : _said,
                onTap: () => _look(ar),
              );
            },
          ),
          const SettingsDivider(),
          KeyValueRow(
            icon: Icons.offline_pin_rounded,
            label: ar ? 'التخزين المحلي' : 'Offline Cache',
            value: context.tr('hive_db_active'),
            valueColor: colors.success,
            showDivider: true,
          ),
          KeyValueRow(
            icon: Icons.business_rounded,
            label: ar ? 'المنشأة' : 'Plant',
            value: context.tr('company_label'),
          ),
        ],
      ),
    );
  }
}
