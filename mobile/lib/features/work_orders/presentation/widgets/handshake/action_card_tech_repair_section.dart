import 'package:flutter/material.dart';
import '../../../../../core/localization/app_strings.dart';
import '../../../../../core/widgets/c_kit.dart';

/// Tells the technician who was given the order to start.
class ActionCardTechRepairSection extends StatelessWidget {
  final bool isProcessing;
  final bool hideActionButtons;
  final VoidCallback onStartRepair;

  const ActionCardTechRepairSection({
    super.key,
    required this.isProcessing,
    this.hideActionButtons = false,
    required this.onStartRepair,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          context.tr('cwo_hs_start_prompt'),
          style: TextStyle(color: cMutedColor(context), fontSize: 12.5),
        ),
        if (!hideActionButtons) ...[
          const SizedBox(height: 12),
          CGradientButton(
            label: isProcessing
                ? context.tr('cwo_hs_starting')
                : context.tr('cwo_hs_start_btn'),
            icon: Icons.play_arrow_rounded,
            loading: isProcessing,
            onPressed: onStartRepair,
          ),
        ],
      ],
    );
  }
}
