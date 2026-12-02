import 'package:flutter/material.dart';
import '../../../../core/localization/app_strings.dart';
import '../../../../core/widgets/c_kit.dart';
import 'wo_visuals.dart';

/// "Repair documentation" card: root cause + actions taken as soft fields.
class RootCauseMaintenanceSection extends StatelessWidget {
  final TextEditingController rootCauseController;
  final TextEditingController actionsTakenController;
  final bool isEnabled;

  const RootCauseMaintenanceSection({
    super.key,
    required this.rootCauseController,
    required this.actionsTakenController,
    required this.isEnabled,
  });

  @override
  Widget build(BuildContext context) {
    final textStyle = TextStyle(color: cTitleColor(context), fontSize: 13.5);
    return WoSection(
      title: context.tr('cwo_repair_doc'),
      margin: EdgeInsets.zero,
      children: [
        TextField(
          controller: rootCauseController,
          enabled: isEnabled,
          minLines: 1,
          maxLines: 3,
          style: textStyle,
          decoration: cInputDecoration(
            context,
            label: context.tr('cwo_root_cause'),
            hint: context.tr('root_cause_hint'),
          ),
        ),
        const SizedBox(height: 12),
        TextField(
          controller: actionsTakenController,
          enabled: isEnabled,
          minLines: 1,
          maxLines: 4,
          style: textStyle,
          decoration: cInputDecoration(
            context,
            label: context.tr('cwo_actions_taken'),
            hint: context.tr('actions_taken_hint'),
          ),
        ),
      ],
    );
  }
}
