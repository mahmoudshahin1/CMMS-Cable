import 'package:flutter/material.dart';

import '../../../../../core/localization/app_strings.dart';
import '../../../../../core/widgets/c_kit.dart';
import '../wo_visuals.dart';

/// "Details" card: fault title (validated) as a soft field, with an optional
/// description field revealed by a "+ description" chip. Extra [trailing]
/// chips (e.g. voice note) can be placed next to it.
class CreateRequestDetailsFields extends StatefulWidget {
  final TextEditingController titleController;
  final TextEditingController descriptionController;
  final Widget? footer;

  const CreateRequestDetailsFields({
    super.key,
    required this.titleController,
    required this.descriptionController,
    this.footer,
  });

  @override
  State<CreateRequestDetailsFields> createState() =>
      _CreateRequestDetailsFieldsState();
}

class _CreateRequestDetailsFieldsState
    extends State<CreateRequestDetailsFields> {
  late bool _showDescription;

  @override
  void initState() {
    super.initState();
    _showDescription = widget.descriptionController.text.trim().isNotEmpty;
  }

  @override
  Widget build(BuildContext context) {
    final style = TextStyle(color: cTitleColor(context), fontSize: 14);
    return WoSection(
      title: context.tr('cwo_details_title'),
      margin: EdgeInsets.zero,
      children: [
        TextFormField(
          controller: widget.titleController,
          style: style,
          decoration: cInputDecoration(
            context,
            label: context.tr('fault_title_field'),
            hint: context.tr('fault_title_hint'),
          ),
          validator: (val) {
            if (val == null || val.trim().isEmpty) {
              return context.tr('fault_title_error');
            }
            return null;
          },
        ),
        if (_showDescription) ...[
          const SizedBox(height: 12),
          TextFormField(
            controller: widget.descriptionController,
            maxLines: 3,
            style: style,
            decoration: cInputDecoration(
              context,
              label: context.tr('additional_notes_field'),
              hint: context.tr('additional_notes_hint'),
            ),
          ),
        ],
        const SizedBox(height: 12),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            if (!_showDescription)
              WoSoftChip(
                label: context.tr('cwo_add_description'),
                icon: Icons.add_rounded,
                onTap: () => setState(() => _showDescription = true),
              ),
          ],
        ),
        if (widget.footer != null) ...[
          const SizedBox(height: 4),
          widget.footer!,
        ],
      ],
    );
  }
}
