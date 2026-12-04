import 'package:flutter/material.dart';

import '../../../../../core/design/components/components.dart';
import '../../../../../core/localization/app_strings.dart';

Future<String?> showPendingPartsSheet(BuildContext context) {
  return showModalBottomSheet<String>(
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

  @override
  void dispose() {
    _noteController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final canSubmit = _noteController.text.trim().isNotEmpty;
    return AppSheet(
      title: context.tr('pp_sheet_title'),
      subtitle: context.tr('pp_sheet_subtitle'),
      body: TextField(
        key: const Key('pp_note_field'),
        controller: _noteController,
        maxLines: 3,
        onChanged: (_) => setState(() {}),
        decoration: InputDecoration(
          labelText: context.tr('pp_note_label'),
          hintText: context.tr('pp_note_hint'),
        ),
      ),
      actions: [
        AppButton.outline(
          label: context.tr('c_cancel'),
          onPressed: () => Navigator.of(context).pop(),
        ),
        AppButton.primary(
          key: const Key('pp_confirm_btn'),
          label: context.tr('pp_confirm_btn'),
          icon: Icons.hourglass_top_rounded,
          fitLabel: true,
          onPressed: canSubmit
              ? () => Navigator.of(context).pop(_noteController.text.trim())
              : null,
        ),
      ],
    );
  }
}
