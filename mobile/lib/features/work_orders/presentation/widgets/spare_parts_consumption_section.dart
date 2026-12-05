import 'package:flutter/material.dart';
import '../../../../core/design/cmms_colors.dart';

import '../../../../core/localization/app_strings.dart';
import '../../../../core/widgets/c_kit.dart';
import '../../domain/enums/work_order_status.dart';
import '../../domain/models/work_order_model.dart';
import 'wo_visuals.dart';

/// Section rendering the spare parts consumed on a work order,
/// plus a button opening the multi-select catalog picker for technicians.
class SparePartsConsumptionSection extends StatelessWidget {
  final WorkOrderModel workOrder;
  final bool isCompleted;
  final bool canAddParts;
  final VoidCallback onOpenPartsPicker;

  const SparePartsConsumptionSection({
    super.key,
    required this.workOrder,
    required this.isCompleted,
    required this.canAddParts,
    required this.onOpenPartsPicker,
  });

  @override
  Widget build(BuildContext context) {
    final canAdd =
        !isCompleted &&
        (workOrder.status == WorkOrderStatus.inProgress ||
            workOrder.status == WorkOrderStatus.pendingParts) &&
        canAddParts;

    return WoSection(
      title: context.tr('cwo_spare_parts'),
      margin: EdgeInsets.zero,
      trailing: CStatusPill(
        label: '${workOrder.spareParts.length}',
        color: CmmsColors.of(context).brand,
      ),
      children: [
        if (workOrder.spareParts.isEmpty)
          Text(
            context.tr('cwo_no_parts'),
            style: TextStyle(
              color: cMutedColor(context),
              fontSize: 12.5,
              fontStyle: FontStyle.italic,
            ),
          )
        else
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: workOrder.spareParts.map((part) {
              return WoSoftChip(
                label: '${part.name} ×${part.quantityUsed}',
                icon: Icons.settings_suggest_rounded,
                color: (Theme.of(context).brightness == Brightness.dark) ? CmmsColors.of(context).brand : CmmsColors.of(context).brand,
              );
            }).toList(),
          ),
        if (canAdd) ...[
          const SizedBox(height: 12),
          CSoftButton(
            key: const Key('cwo_open_parts_picker_btn'),
            label: context.tr('parts_add_btn'),
            icon: Icons.add_shopping_cart_rounded,
            onPressed: onOpenPartsPicker,
          ),
        ],
      ],
    );
  }
}
