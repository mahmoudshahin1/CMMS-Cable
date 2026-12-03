import 'package:flutter/material.dart';

import '../../../../../core/localization/app_strings.dart';
import '../../../../../core/widgets/c_kit.dart';

/// Full-width gradient pill submit action for a new repair request.
class CreateRequestSubmitButton extends StatelessWidget {
  final bool isSubmitting;
  final VoidCallback? onSubmit;

  const CreateRequestSubmitButton({
    super.key,
    required this.isSubmitting,
    required this.onSubmit,
  });

  @override
  Widget build(BuildContext context) {
    return CGradientButton(
      height: 58,
      label: isSubmitting
          ? context.tr('submitting_request')
          : context.tr('submit_work_order_btn'),
      icon: Icons.arrow_forward_rounded,
      loading: isSubmitting,
      onPressed: onSubmit,
    );
  }
}
