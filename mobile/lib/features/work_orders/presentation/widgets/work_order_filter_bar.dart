import 'package:flutter/material.dart';
import '../../../../core/localization/app_strings.dart';
import '../../../../core/widgets/c_kit.dart';
import '../../domain/enums/work_order_status.dart';

/// Horizontal pill filter bar (Concept C [CChip]) for filtering work orders
/// by status.
class WorkOrderFilterBar extends StatelessWidget {
  final WorkOrderStatus? selectedStatus;
  final ValueChanged<WorkOrderStatus?> onStatusChanged;

  const WorkOrderFilterBar({
    super.key,
    required this.selectedStatus,
    required this.onStatusChanged,
  });

  static const List<WorkOrderStatus?> _filters = [
    null,
    WorkOrderStatus.open,
    WorkOrderStatus.assigned,
    WorkOrderStatus.inProgress,
    WorkOrderStatus.pendingParts,
    WorkOrderStatus.completed,
    WorkOrderStatus.verified,
    WorkOrderStatus.verifiedClosed,
  ];

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 62,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        clipBehavior: Clip.none,
        padding: const EdgeInsetsDirectional.fromSTEB(16, 10, 16, 10),
        itemCount: _filters.length,
        separatorBuilder: (_, _) => const SizedBox(width: 8),
        itemBuilder: (context, i) {
          final status = _filters[i];
          return Center(
            child: CChip(
              label: status == null
                  ? context.tr('filter_all_label')
                  : context.tr('cwo_st_${status.name}'),
              selected: selectedStatus == status,
              onTap: () => onStatusChanged(status),
            ),
          );
        },
      ),
    );
  }
}
