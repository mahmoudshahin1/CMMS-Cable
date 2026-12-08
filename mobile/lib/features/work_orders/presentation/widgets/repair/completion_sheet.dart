import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../../../core/design/app_typography.dart';
import '../../../../../core/design/cmms_colors.dart';
import '../../../../../core/design/components/components.dart';
import '../../../../../core/design/tokens.dart';
import '../../../../../core/localization/app_strings.dart';
import '../../../data/failure_codes_repository.dart';
import '../../../domain/models/work_order_model.dart';

Future<({int? downtimeMinutes})?> showCompletionSheet(
  BuildContext context, {
  required WorkOrderModel workOrder,
  required String rootCause,
  required String actionsTaken,
  String? failureCode,
  required int initialDowntimeMinutes,
}) {
  return showModalBottomSheet<({int? downtimeMinutes})>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Colors.transparent,
    builder: (_) => _CompletionSheetContent(
      workOrder: workOrder,
      rootCause: rootCause,
      actionsTaken: actionsTaken,
      failureCode: failureCode,
      initialDowntimeMinutes: initialDowntimeMinutes,
    ),
  );
}

class _CompletionSheetContent extends StatefulWidget {
  final WorkOrderModel workOrder;
  final String rootCause;
  final String actionsTaken;
  final String? failureCode;
  final int initialDowntimeMinutes;

  const _CompletionSheetContent({
    required this.workOrder,
    required this.rootCause,
    required this.actionsTaken,
    this.failureCode,
    required this.initialDowntimeMinutes,
  });

  @override
  State<_CompletionSheetContent> createState() =>
      _CompletionSheetContentState();
}

class _CompletionSheetContentState extends State<_CompletionSheetContent> {
  late final TextEditingController _downtimeController;
  bool _isEditingDowntime = false;

  @override
  void initState() {
    super.initState();
    _downtimeController = TextEditingController(
      text: widget.initialDowntimeMinutes.toString(),
    );
  }

  @override
  void dispose() {
    _downtimeController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = CmmsColors.of(context);
    final parsed = int.tryParse(_downtimeController.text.trim());
    final validDowntime = parsed != null && parsed >= 0;
    final fc = FailureCodesRepository.findDefaultByCode(widget.failureCode);

    return AppSheet(
      title: context.tr('repair_completion_title'),
      subtitle: context.tr('repair_completion_subtitle'),
      body: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          AppCard(
            variant: AppCardVariant.outlined,
            padding: const EdgeInsets.all(AppSpace.sm + 4),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (widget.failureCode != null &&
                    widget.failureCode!.isNotEmpty)
                  KeyValueRow(
                    label: context.tr('fc_label'),
                    value: fc != null
                        ? fc.label(context.isArabic)
                        : widget.failureCode!,
                    trailing: fc != null
                        ? Text(
                            widget.failureCode!,
                            textDirection: TextDirection.ltr,
                            style: AppText.caption(context)
                                .copyWith(color: colors.inkMuted),
                          )
                        : null,
                    showDivider: true,
                  ),
                KeyValueRow(
                  label: context.tr('cwo_root_cause'),
                  value: widget.rootCause,
                  showDivider: true,
                ),
                KeyValueRow(
                  label: context.tr('cwo_actions_taken'),
                  value: widget.actionsTaken,
                  showDivider: true,
                ),
                const SizedBox(height: AppSpace.xs),
                Text(
                  context.tr('cwo_spare_parts'),
                  style: AppText.label(context).copyWith(
                    color: colors.inkMuted,
                  ),
                ),
                const SizedBox(height: AppSpace.xs + 2),
                if (widget.workOrder.spareParts.isEmpty)
                  Text(
                    context.tr('repair_no_parts_selected'),
                    style: AppText.body(context).copyWith(
                      color: colors.ink,
                      fontWeight: FontWeight.w600,
                    ),
                  )
                else
                  Column(
                    children: [
                      for (final part in widget.workOrder.spareParts)
                        Padding(
                          key: Key('completion_part_row_${part.id}'),
                          padding: const EdgeInsets.only(bottom: AppSpace.xs + 2),
                          child: Row(
                            children: [
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      part.name,
                                      style: AppText.body(context).copyWith(
                                        color: colors.ink,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                    if (part.partNumber.isNotEmpty)
                                      Text(
                                        part.partNumber,
                                        textDirection: TextDirection.ltr,
                                        style: AppText.caption(context)
                                            .copyWith(color: colors.inkMuted),
                                      ),
                                  ],
                                ),
                              ),
                              const SizedBox(width: AppSpace.sm),
                              Directionality(
                                textDirection: TextDirection.ltr,
                                child: StatusChip(
                                  label: '× ${part.quantityUsed}',
                                  fg: colors.brand,
                                  bg: colors.brand.withValues(alpha: 0.12),
                                  icon: Icons.inventory_2_outlined,
                                  compact: true,
                                ),
                              ),
                            ],
                          ),
                        ),
                    ],
                  ),
              ],
            ),
          ),
          const SizedBox(height: AppSpace.md),
          if (!_isEditingDowntime)
            Container(
              key: const Key('completion_downtime_readonly'),
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpace.md,
                vertical: AppSpace.sm + 2,
              ),
              decoration: BoxDecoration(
                color: colors.surfaceAlt,
                borderRadius: AppRadius.mdAll,
                border: Border.all(color: colors.border),
              ),
              child: Row(
                children: [
                  Icon(Icons.timer_outlined, size: 20, color: colors.brand),
                  const SizedBox(width: AppSpace.sm),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          context.tr('repair_downtime_label'),
                          style: AppText.caption(context)
                              .copyWith(color: colors.inkMuted),
                        ),
                        Text(
                          context.isArabic
                              ? '${widget.initialDowntimeMinutes} دقيقة (محسوب من وقت البلاغ)'
                              : '${widget.initialDowntimeMinutes} min (auto from report)',
                          style: AppText.body(context).copyWith(
                            color: colors.ink,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ],
                    ),
                  ),
                  TextButton(
                    key: const Key('completion_downtime_edit_btn'),
                    onPressed: () => setState(() => _isEditingDowntime = true),
                    child: Text(context.isArabic ? 'تعديل' : 'Edit'),
                  ),
                ],
              ),
            )
          else
            TextField(
              key: const Key('completion_downtime_field'),
              controller: _downtimeController,
              keyboardType: TextInputType.number,
              inputFormatters: [FilteringTextInputFormatter.digitsOnly],
              onChanged: (_) => setState(() {}),
              decoration: InputDecoration(
                labelText: context.tr('repair_downtime_label'),
                prefixIcon: const Icon(Icons.timer_outlined),
              ),
            ),
        ],
      ),
      actions: [
        AppButton.outline(
          label: context.tr('c_cancel'),
          onPressed: () => Navigator.of(context).pop(),
        ),
        AppButton.primary(
          key: const Key('cwo_confirm_complete_btn'),
          label: context.tr('repair_confirm_complete_btn'),
          icon: Icons.check_rounded,
          onPressed: !_isEditingDowntime
              ? () => Navigator.of(context).pop((downtimeMinutes: null))
              : (validDowntime
                    ? () => Navigator.of(context).pop((downtimeMinutes: parsed))
                    : null),
        ),
      ],
    );
  }
}
