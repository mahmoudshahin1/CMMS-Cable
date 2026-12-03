import 'package:flutter/material.dart';

import '../../../../../core/localization/app_strings.dart';

/// Header step-progress strip: three rounded bars (white = done) plus a
/// "Step N of 3" label.
class CreateRequestStepProgress extends StatelessWidget {
  /// Number of completed steps (0..[total]).
  final int completed;
  final int total;

  const CreateRequestStepProgress({
    super.key,
    required this.completed,
    this.total = 3,
  });

  @override
  Widget build(BuildContext context) {
    final current = completed.clamp(1, total);
    return Row(
      children: [
        Expanded(
          child: Row(
            children: [
              for (var i = 0; i < total; i++) ...[
                if (i > 0) const SizedBox(width: 6),
                Expanded(
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 250),
                    height: 5,
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(
                        alpha: i < completed ? 1 : 0.3,
                      ),
                      borderRadius: BorderRadius.circular(3),
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(width: 12),
        Text(
          context.trArgs('cwo_step_progress', {
            'n': '$current',
            'total': '$total',
          }),
          style: TextStyle(
            color: Colors.white.withValues(alpha: 0.9),
            fontSize: 12,
            fontWeight: FontWeight.w700,
          ),
        ),
      ],
    );
  }
}
