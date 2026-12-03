import 'package:flutter/material.dart';
import '../../../../../core/localization/app_strings.dart';
import '../../../../../core/widgets/c_kit.dart';

/// Action button section for Supervisor to approve and close work orders (Step 5).
class ActionCardSupervisorCloseSection extends StatelessWidget {
  final bool isProcessing;
  final VoidCallback onApproveAndClose;

  const ActionCardSupervisorCloseSection({
    super.key,
    required this.isProcessing,
    required this.onApproveAndClose,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          context.tr('cwo_hs_close_prompt'),
          style: TextStyle(color: cMutedColor(context), fontSize: 12.5),
        ),
        const SizedBox(height: 12),
        CGradientButton(
          label: isProcessing
              ? context.tr('cwo_hs_closing')
              : context.tr('cwo_hs_close_btn'),
          icon: Icons.task_alt_rounded,
          loading: isProcessing,
          onPressed: onApproveAndClose,
        ),
      ],
    );
  }
}
