import 'package:flutter/material.dart';

import '../../../../../core/design/app_typography.dart';
import '../../../../../core/design/cmms_colors.dart';
import '../../../../../core/design/components/components.dart';
import '../../../../../core/design/tokens.dart';
import '../../../../../core/localization/app_strings.dart';
import '../../../../assets/domain/models/machine_model.dart';
import '../../../../machine_reports/presentation/screens/internal_stop_screen.dart';

/// The first question on a machine: a fault for maintenance, or a stop of the work itself,
/// which is only kept on the machine and has its own page.
class ReportKindPicker extends StatelessWidget {
  final MachineModel machine;
  final bool faultChosen;

  /// Null while the fault is being sent.
  final VoidCallback? onFault;
  const ReportKindPicker({super.key, required this.machine, required this.faultChosen, required this.onFault});

  Future<void> _logStop(BuildContext context) async {
    final navigator = Navigator.of(context);
    final saved =
        await navigator.push<bool>(MaterialPageRoute(builder: (_) => InternalStopScreen(initialMachine: machine)));
    // Done here, unless a fault was being written too.
    if (saved == true && !faultChosen && context.mounted) navigator.pop();
  }

  @override
  Widget build(BuildContext context) {
    final isAr = context.isArabic;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      SectionHeader(title: isAr ? 'الماكينة وقفت ليه؟' : 'Why did it stop?'),
      const SizedBox(height: AppSpace.xs),
      IntrinsicHeight(
        child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Expanded(
            child: ChoiceTile(
              key: const Key('report_kind_fault'),
              icon: Icons.build_rounded,
              label: isAr ? 'عطل صيانة' : 'Maintenance fault',
              selected: faultChosen,
              onTap: onFault,
            ),
          ),
          const SizedBox(width: AppSpace.xs),
          Expanded(
            child: ChoiceTile(
              key: const Key('report_kind_stop'),
              icon: Icons.timer_outlined,
              label: isAr ? 'توقف داخلي' : 'Internal stop',
              selected: false,
              onTap: onFault == null ? null : () => _logStop(context),
            ),
          ),
        ]),
      ),
      const SizedBox(height: AppSpace.xxs),
      Text(
        isAr
            ? 'العطل بيوصل للصيانة. التوقف الداخلي (تغيير مقاس، راحة…) بيتسجل على الماكينة بس.'
            : 'A fault goes to maintenance. An internal stop (size change, a break…) is only kept on the machine.',
        style: AppText.caption(context, color: CmmsColors.of(context).inkMuted),
      ),
    ]);
  }
}
