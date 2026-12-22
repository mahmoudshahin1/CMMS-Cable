import 'package:flutter/material.dart';

import '../../../../../core/design/app_typography.dart';
import '../../../../../core/design/cmms_colors.dart';
import '../../../../../core/design/components/components.dart';
import '../../../../../core/design/tokens.dart';
import '../../../../../core/localization/app_strings.dart';
import '../../../../../core/utils/digits.dart';
import '../../../domain/models/spare_part_model.dart';

/// One part taken for the repair. With [onReturn], what was not used can go
/// back to the store.
class UsedPartRow extends StatelessWidget {
  final SparePartModel part;
  final VoidCallback? onReturn;
  const UsedPartRow({super.key, required this.part, this.onReturn});

  @override
  Widget build(BuildContext context) {
    final colors = CmmsColors.of(context);
    final isAr = context.isArabic;
    return Container(
      margin: const EdgeInsets.only(bottom: AppSpace.sm),
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpace.sm + 4,
        vertical: AppSpace.sm + 2,
      ),
      decoration: BoxDecoration(
        color: colors.surfaceAlt,
        borderRadius: AppRadius.mdAll,
        border: Border.all(color: colors.border),
      ),
      child: Row(
        children: [
          Icon(Icons.settings_suggest_rounded, size: 18, color: colors.brand),
          const SizedBox(width: AppSpace.sm + 2),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  part.name,
                  style: AppText.label(context)
                      .copyWith(color: colors.ink, fontSize: 13.5),
                ),
                if (part.partNumber.isNotEmpty)
                  Text(
                    part.partNumber,
                    textDirection: TextDirection.ltr,
                    style: AppText.caption(context)
                        .copyWith(color: colors.inkMuted),
                  ),
                if (part.returnedQuantity > 0)
                  Text(
                    isAr
                        ? 'رجع للمخزن: ${formatQuantity(part.returnedQuantity)}'
                        : 'Given back: ${formatQuantity(part.returnedQuantity)}',
                    style: AppText.caption(context)
                        .copyWith(color: colors.success),
                  ),
              ],
            ),
          ),
          if (onReturn != null && part.keptQuantity > 0)
            TextButton(
              key: Key('return_part_${part.id}'),
              onPressed: onReturn,
              child: Text(isAr ? 'رجّع للمخزن' : 'Give back'),
            ),
          const SizedBox(width: AppSpace.xs),
          Directionality(
            textDirection: TextDirection.ltr,
            child: StatusChip(
              label: '× ${formatQuantity(part.quantityUsed)}',
              bg: colors.brand.withValues(alpha: 0.14),
              fg: colors.brand,
              icon: Icons.tag_rounded,
              compact: true,
            ),
          ),
        ],
      ),
    );
  }
}

/// Asks how much of [part] goes back to the store.
Future<double?> showReturnPartSheet(BuildContext context, SparePartModel part) {
  final isAr = context.isArabic;
  final controller =
      TextEditingController(text: formatQuantity(part.keptQuantity));
  double? quantity() {
    final q = double.tryParse(normalizeDigits(controller.text));
    return q != null && q > 0 && q <= part.keptQuantity ? q : null;
  }

  return showModalBottomSheet<double>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Colors.transparent,
    builder: (_) => StatefulBuilder(
      builder: (sheet, setSheet) => AppSheet(
        title: isAr ? 'رجّع للمخزن' : 'Give back to the store',
        subtitle: part.name,
        body: TextField(
          key: const Key('return_quantity_field'),
          controller: controller,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          onChanged: (_) => setSheet(() {}),
          decoration: InputDecoration(
            labelText: isAr ? 'الكمية اللي متستخدمتش' : 'Quantity not used',
            errorText: quantity() == null
                ? (isAr
                    ? 'اكتب رقم لحد ${formatQuantity(part.keptQuantity)}'
                    : 'Write a number up to ${formatQuantity(part.keptQuantity)}')
                : null,
          ),
        ),
        actions: [
          AppButton.primary(
            key: const Key('return_quantity_confirm'),
            label: isAr ? 'رجّع' : 'Give back',
            expanded: true,
            onPressed: quantity() == null
                ? null
                : () => Navigator.of(sheet).pop(quantity()),
          ),
        ],
      ),
    ),
  );
}
