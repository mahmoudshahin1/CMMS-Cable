import 'package:flutter/material.dart';

import '../../../../../core/theme/c_palette.dart';
import '../../../../../core/widgets/c_kit.dart';
import '../../../domain/models/work_order_model.dart';
import '../../screens/work_order_detail_screen.dart';
import '../wo_visuals.dart';

/// Muted card for a recently repaired work order (green strip + check).
class CompletedRepairCard extends StatelessWidget {
  final WorkOrderModel workOrder;

  const CompletedRepairCard({super.key, required this.workOrder});

  @override
  Widget build(BuildContext context) {
    final muted = cMutedColor(context);
    return Opacity(
      opacity: 0.85,
      child: CAccentCard(
        accent: CPalette.done.withValues(alpha: 0.7),
        sideStrip: true,
        margin: const EdgeInsets.only(bottom: 10),
        onTap: () {
          Navigator.of(context).push(
            MaterialPageRoute(
              builder: (context) => WorkOrderDetailScreen(workOrder: workOrder),
            ),
          );
        },
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    workOrder.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: muted,
                      fontSize: 14,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    '${woNumber(workOrder.id)} · '
                    '${woStatusLabel(context, workOrder.status)} · '
                    '${woAgeText(context, workOrder.completedAt ?? workOrder.createdAt)}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: muted, fontSize: 11.5),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            const Icon(Icons.check_rounded, color: CPalette.done, size: 22),
          ],
        ),
      ),
    );
  }
}
