import 'package:flutter/material.dart';
import '../../../../core/localization/app_strings.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/c_palette.dart';
import '../../../../core/widgets/c_kit.dart';
import '../../domain/enums/work_order_status.dart';
import '../../domain/models/work_order_model.dart';
import 'wo_visuals.dart';

/// Section rendering the spare parts consumed on a work order,
/// plus the input form for maintenance technicians when repair is active.
class SparePartsConsumptionSection extends StatelessWidget {
  final WorkOrderModel workOrder;
  final bool isCompleted;
  final bool canAddParts;
  final TextEditingController partNameController;
  final TextEditingController partQtyController;
  final VoidCallback onAddSparePart;

  const SparePartsConsumptionSection({
    super.key,
    required this.workOrder,
    required this.isCompleted,
    required this.canAddParts,
    required this.partNameController,
    required this.partQtyController,
    required this.onAddSparePart,
  });

  @override
  Widget build(BuildContext context) {
    final showInputForm =
        !isCompleted &&
        workOrder.status == WorkOrderStatus.inProgress &&
        canAddParts;
    final textStyle = TextStyle(color: cTitleColor(context), fontSize: 13.5);

    return WoSection(
      title: context.tr('cwo_spare_parts'),
      margin: EdgeInsets.zero,
      trailing: CStatusPill(
        label: '${workOrder.spareParts.length}',
        color: CPalette.sky,
      ),
      children: [
        if (workOrder.spareParts.isEmpty && !showInputForm)
          Text(
            context.tr('cwo_no_parts'),
            style: TextStyle(
              color: cMutedColor(context),
              fontSize: 12,
              fontStyle: FontStyle.italic,
            ),
          ),
        if (workOrder.spareParts.isNotEmpty)
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: workOrder.spareParts.map((part) {
              return WoSoftChip(
                label: '${part.name} ×${part.quantityUsed}',
                icon: Icons.settings_suggest_rounded,
                color: context.isDarkMode ? CPalette.sky : CPalette.blue,
              );
            }).toList(),
          ),
        if (showInputForm) ...[
          if (workOrder.spareParts.isNotEmpty) const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: partNameController,
                  style: textStyle,
                  decoration: cInputDecoration(
                    context,
                    hint: context.tr('cwo_part_name_hint'),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              SizedBox(
                width: 72,
                child: TextField(
                  controller: partQtyController,
                  keyboardType: TextInputType.number,
                  textAlign: TextAlign.center,
                  style: textStyle,
                  decoration: cInputDecoration(
                    context,
                    hint: context.tr('cwo_qty_hint'),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Material(
                shape: const CircleBorder(),
                clipBehavior: Clip.antiAlias,
                child: Ink(
                  width: 48,
                  height: 48,
                  decoration: const BoxDecoration(
                    gradient: CPalette.buttonGradient,
                    shape: BoxShape.circle,
                  ),
                  child: InkWell(
                    onTap: onAddSparePart,
                    child: const Icon(
                      Icons.add_rounded,
                      color: Colors.white,
                      size: 26,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ],
      ],
    );
  }
}
