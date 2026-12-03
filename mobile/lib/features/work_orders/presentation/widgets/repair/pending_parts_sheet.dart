import 'package:flutter/material.dart';

import '../../../../../core/localization/app_strings.dart';
import '../../../../../core/theme/c_palette.dart';
import '../../../../../core/widgets/c_kit.dart';

Future<String?> showPendingPartsSheet(BuildContext context) {
  return showCSheet<String>(
    context: context,
    builder: (ctx) => const _PendingPartsSheetContent(),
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
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            const CIconTile(
              icon: Icons.hourglass_bottom_rounded,
              color: CPalette.medium,
              size: 46,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    context.tr('pp_sheet_title'),
                    style: TextStyle(
                      color: cTitleColor(context),
                      fontSize: 17,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    context.tr('pp_sheet_subtitle'),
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
        const SizedBox(height: 14),
        TextField(
          key: const Key('pp_note_field'),
          controller: _noteController,
          maxLines: 3,
          onChanged: (_) => setState(() {}),
          decoration: cInputDecoration(
            context,
            label: context.tr('pp_note_label'),
            hint: context.tr('pp_note_hint'),
          ),
        ),
        const SizedBox(height: 16),
        CGradientButton(
          key: const Key('pp_confirm_btn'),
          label: context.tr('pp_confirm_btn'),
          icon: Icons.hourglass_top_rounded,
          solidColor: CPalette.medium,
          onPressed: canSubmit
              ? () => Navigator.of(context).pop(_noteController.text.trim())
              : null,
        ),
      ],
    );
  }
}
