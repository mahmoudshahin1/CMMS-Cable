import 'package:flutter/material.dart';
import '../../../../../core/design/cmms_colors.dart';

import '../../../../../core/localization/app_strings.dart';
import '../../../../../core/widgets/c_kit.dart';
import '../../../domain/models/catalog_part.dart';
import '../../../domain/models/spare_part_model.dart';
import 'localized_unit.dart';
import 'quantity_stepper.dart';

class PartsPickerRow extends StatelessWidget {
  final CatalogPart part;
  final bool selected;
  final double quantity;
  final bool overStock;
  final VoidCallback onToggle;
  final ValueChanged<double> onQtyChanged;

  const PartsPickerRow({
    super.key,
    required this.part,
    required this.selected,
    required this.quantity,
    required this.overStock,
    required this.onToggle,
    required this.onQtyChanged,
  });

  Color get _stockColor {
    if (part.onHand <= 0) return CmmsColors.light.danger;
    if (part.onHand <= part.reorderLevel) return CmmsColors.light.info;
    return CmmsColors.light.success;
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      decoration: BoxDecoration(
        color: cCardColor(context),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: selected
              ? (overStock ? CmmsColors.light.danger : CmmsColors.light.brand)
              : Colors.black.withValues(alpha: 0.06),
          width: selected ? 1.5 : 1,
        ),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onToggle,
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Checkbox(
                    value: selected,
                    onChanged: (_) => onToggle(),
                    activeColor: CmmsColors.light.brand,
                  ),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          part.name,
                          style: TextStyle(
                            color: cTitleColor(context),
                            fontSize: 14,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          [
                            part.code,
                            if (part.location?.trim().isNotEmpty ?? false)
                              part.location!.trim(),
                          ].join(' · '),
                          textDirection: TextDirection.ltr,
                          style: TextStyle(
                            color: cMutedColor(context),
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                  ),
                  CStatusPill(
                    label: part.onHand <= 0
                        ? (context.isArabic ? 'خلصت' : 'None left')
                        : context.trArgs('parts_stock_label', {
                            'qty': formatQuantity(part.onHand),
                            'unit': localizedUnit(context, part.unit),
                          }),
                    color: _stockColor,
                  ),
                ],
              ),
              if (selected) ...[
                const SizedBox(height: 10),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    if (overStock)
                      Expanded(
                        child: Text(
                          context.trArgs('parts_over_stock_warn', {
                            'qty': formatQuantity(part.onHand),
                          }),
                          style: TextStyle(
                            color: CmmsColors.light.danger,
                            fontSize: 12,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      )
                    else
                      const Spacer(),
                    QuantityStepper(
                      value: quantity,
                      isPiece: part.isPiece,
                      onChanged: onQtyChanged,
                    ),
                  ],
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
