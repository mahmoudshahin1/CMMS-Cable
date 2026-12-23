import 'package:flutter/material.dart';

import '../../../../../core/design/app_typography.dart';
import '../../../../../core/design/cmms_colors.dart';
import '../../../../../core/design/components/components.dart';
import '../../../../../core/design/tokens.dart';
import '../../../../../core/localization/app_strings.dart';
import '../../../domain/field_facts.dart';

typedef HoldAnswer = ({String reason, String note});

/// What the work waits for. The reason is enough; details are for who has them.
Future<HoldAnswer?> showPendingPartsSheet(BuildContext context) {
  return showModalBottomSheet<HoldAnswer>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Colors.transparent,
    builder: (_) => const _PendingPartsSheetContent(),
  );
}

class _PendingPartsSheetContent extends StatefulWidget {
  const _PendingPartsSheetContent();

  @override
  State<_PendingPartsSheetContent> createState() =>
      _PendingPartsSheetContentState();
}

class _PendingPartsSheetContentState extends State<_PendingPartsSheetContent> {
  final _noteController = TextEditingController();
  FieldChoice? _reason;

  @override
  void dispose() {
    _noteController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isAr = context.isArabic;
    final reason = _reason;
    return AppSheet(
      title: isAr ? 'الشغل متعلّق على إيه؟' : 'What is the work waiting for?',
      body: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            spacing: AppSpace.xs,
            runSpacing: AppSpace.xs,
            children: [
              for (final r in holdReasons)
                ChoiceChip(
                  key: Key('hold_${r.code}'),
                  label: Text(isAr ? r.ar : r.en),
                  showCheckmark: false,
                  selected: reason == r,
                  onSelected: (_) => setState(() => _reason = r),
                ),
            ],
          ),
          if (reason != null && reason.outside) ...[
            const SizedBox(height: AppSpace.xs),
            Text(
              isAr ? 'الوقت ده مش محسوب على الصيانة.' : 'This time does not count against maintenance.',
              style: AppText.caption(context).copyWith(color: CmmsColors.of(context).inkMuted),
            ),
          ],
          const SizedBox(height: AppSpace.sm),
          TextField(
            key: const Key('pp_note_field'),
            controller: _noteController,
            minLines: 1,
            maxLines: 3,
            decoration: InputDecoration(
              labelText: isAr ? 'تفاصيل (اختياري)' : 'Details (optional)',
              hintText: isAr ? 'القطعة، المورد، الورشة...' : 'The part, the supplier...',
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
          key: const Key('pp_confirm_btn'),
          label: isAr ? 'علّق الشغل' : 'Put on hold',
          icon: Icons.hourglass_top_rounded,
          fitLabel: true,
          onPressed: reason == null
              ? null
              : () {
                  final note = _noteController.text.trim();
                  Navigator.of(context).pop((
                    reason: reason.code,
                    note: note.isEmpty ? reason.ar : note,
                  ));
                },
        ),
      ],
    );
  }
}
