import 'package:flutter/material.dart';

import '../../../../../core/design/app_typography.dart';
import '../../../../../core/design/cmms_colors.dart';
import '../../../../../core/design/tokens.dart';
import '../../../../../core/localization/app_strings.dart';

/// Fault title (validated) and optional expandable description fields,
/// rendered bare inside the "المشكلة" section card.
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
    final colors = CmmsColors.of(context);
    final style = AppText.body(context).copyWith(color: colors.ink);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TextFormField(
          controller: widget.titleController,
          style: style,
          decoration: InputDecoration(
            labelText: context.tr('fault_title_field'),
            hintText: context.tr('fault_title_hint'),
          ),
          validator: (val) {
            if (val == null || val.trim().isEmpty) {
              return context.tr('fault_title_error');
            }
            return null;
          },
        ),
        if (_showDescription) ...[
          const SizedBox(height: AppSpace.sm + 4),
          TextFormField(
            controller: widget.descriptionController,
            maxLines: 3,
            style: style,
            decoration: InputDecoration(
              labelText: context.tr('additional_notes_field'),
              hintText: context.tr('additional_notes_hint'),
            ),
          ),
        ] else ...[
          const SizedBox(height: AppSpace.sm),
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: ActionChip(
              avatar: Icon(Icons.add_rounded, size: 16, color: colors.brand),
              label: Text(
                context.tr('cwo_add_description'),
                style: AppText.caption(context).copyWith(
                  color: colors.brand,
                  fontWeight: FontWeight.w700,
                ),
              ),
              backgroundColor: colors.brand.withValues(alpha: 0.10),
              side: BorderSide(color: colors.brand.withValues(alpha: 0.25)),
              onPressed: () => setState(() => _showDescription = true),
            ),
          ),
        ],
        if (widget.footer != null) ...[
          const SizedBox(height: AppSpace.xs),
          widget.footer!,
        ],
      ],
    );
  }
}
