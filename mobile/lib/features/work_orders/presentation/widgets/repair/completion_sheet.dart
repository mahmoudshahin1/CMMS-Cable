import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../../../core/localization/app_strings.dart';
import '../../../../../core/theme/c_palette.dart';
import '../../../../../core/utils/bidi_text.dart';
import '../../../../../core/widgets/c_kit.dart';
import '../../../data/failure_codes_repository.dart';
import '../../../domain/models/work_order_model.dart';

Future<({int downtimeMinutes})?> showCompletionSheet(
  BuildContext context, {
  required WorkOrderModel workOrder,
  required String rootCause,
  required String actionsTaken,
  String? failureCode,
  required int initialDowntimeMinutes,
}) {
  return showCSheet<({int downtimeMinutes})>(
    context: context,
    builder: (ctx) => _CompletionSheetContent(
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
    final parsed = int.tryParse(_downtimeController.text.trim());
    final validDowntime = parsed != null && parsed >= 0;

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            const CIconTile(
              icon: Icons.task_alt_rounded,
              color: CPalette.done,
              size: 46,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    context.tr('repair_completion_title'),
                    style: TextStyle(
                      color: cTitleColor(context),
                      fontSize: 17,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    context.tr('repair_completion_subtitle'),
                    style: TextStyle(
                      color: cMutedColor(context),
                      fontSize: 12.5,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 16),
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: cFieldColor(context),
            borderRadius: BorderRadius.circular(16),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (widget.failureCode != null &&
                  widget.failureCode!.isNotEmpty) ...[
                Builder(
                  builder: (ctx) {
                    final fc = FailureCodesRepository.findDefaultByCode(
                      widget.failureCode,
                    );
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          ctx.tr('fc_label'),
                          style: TextStyle(
                            color: cMutedColor(ctx),
                            fontSize: 11.5,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          fc != null
                              ? fc.label(ctx.isArabic)
                              : widget.failureCode!,
                          style: TextStyle(
                            color: cTitleColor(ctx),
                            fontSize: 13.5,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        Text(
                          widget.failureCode!,
                          textDirection: TextDirection.ltr,
                          style: TextStyle(
                            color: cMutedColor(ctx),
                            fontSize: 11.5,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    );
                  },
                ),
                const SizedBox(height: 10),
              ],
              _SummaryLine(
                label: context.tr('cwo_root_cause'),
                value: widget.rootCause,
              ),
              const SizedBox(height: 8),
              _SummaryLine(
                label: context.tr('cwo_actions_taken'),
                value: widget.actionsTaken,
              ),
              const SizedBox(height: 10),
              Text(
                context.tr('cwo_spare_parts'),
                style: TextStyle(
                  color: cMutedColor(context),
                  fontSize: 11.5,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 6),
              if (widget.workOrder.spareParts.isEmpty)
                Text(
                  context.tr('repair_no_parts_selected'),
                  style: TextStyle(
                    color: cTitleColor(context),
                    fontSize: 13.5,
                    fontWeight: FontWeight.w700,
                  ),
                )
              else
                Column(
                  children: [
                    for (final part in widget.workOrder.spareParts)
                      Padding(
                        key: Key('completion_part_row_${part.id}'),
                        padding: const EdgeInsets.only(bottom: 6),
                        child: Row(
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    part.name,
                                    style: TextStyle(
                                      color: cTitleColor(context),
                                      fontSize: 13.5,
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                                  if (part.partNumber.isNotEmpty)
                                    Text(
                                      part.partNumber,
                                      textDirection: TextDirection.ltr,
                                      style: TextStyle(
                                        color: cMutedColor(context),
                                        fontSize: 11.5,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                ],
                              ),
                            ),
                            const SizedBox(width: 8),
                            Directionality(
                              textDirection: TextDirection.ltr,
                              child: CStatusPill(
                                label: '× ${part.quantityUsed}',
                                color: CPalette.sky,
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
        const SizedBox(height: 14),
        TextField(
          controller: _downtimeController,
          keyboardType: TextInputType.number,
          inputFormatters: [FilteringTextInputFormatter.digitsOnly],
          onChanged: (_) => setState(() {}),
          decoration: cInputDecoration(
            context,
            label: context.tr('repair_downtime_label'),
            prefixIcon: Icons.timer_outlined,
          ),
        ),
        const SizedBox(height: 18),
        CGradientButton(
          key: const Key('cwo_confirm_complete_btn'),
          label: context.tr('repair_confirm_complete_btn'),
          icon: Icons.check_rounded,
          solidColor: CPalette.done,
          onPressed: validDowntime
              ? () => Navigator.of(context).pop((downtimeMinutes: parsed))
              : null,
        ),
      ],
    );
  }
}

class _SummaryLine extends StatelessWidget {
  final String label;
  final String value;

  const _SummaryLine({required this.label, required this.value});

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: TextStyle(
            color: cMutedColor(context),
            fontSize: 11.5,
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: 2),
        Text(
          value,
          textDirection: textDirectionFor(value),
          style: TextStyle(
            color: cTitleColor(context),
            fontSize: 13.5,
            fontWeight: FontWeight.w800,
          ),
        ),
      ],
    );
  }
}
