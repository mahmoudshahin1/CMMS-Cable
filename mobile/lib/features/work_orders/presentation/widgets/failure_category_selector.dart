import 'package:flutter/material.dart';

import '../../../../core/design/app_typography.dart';
import '../../../../core/design/cmms_colors.dart';
import '../../../../core/design/components/components.dart';
import '../../../../core/design/tokens.dart';
import '../../../../core/localization/app_strings.dart';
import '../../domain/models/failure_category.dart';

/// Single-select Breakdown Type dropdown with the exact 3 canonical options
/// (`mechanical`, `electrical`, `mechanical_electrical`).
class BreakdownTypeDropdown extends StatelessWidget {
  final String? value;
  final ValueChanged<String?> onChanged;
  final String? errorText;
  final bool required;

  const BreakdownTypeDropdown({
    super.key,
    required this.value,
    required this.onChanged,
    this.errorText,
    this.required = true,
  });

  @override
  Widget build(BuildContext context) {
    final colors = CmmsColors.of(context);
    final isAr = context.isArabic;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text.rich(
          TextSpan(
            text: isAr ? 'نوع العطل' : 'Breakdown type',
            style: AppText.caption(context).copyWith(
              color: colors.inkMuted,
              fontWeight: FontWeight.w700,
            ),
            children: required
                ? [
                    TextSpan(
                      text: ' *',
                      style: TextStyle(color: colors.danger),
                    ),
                  ]
                : const [],
          ),
        ),
        const SizedBox(height: AppSpace.sm),
        DropdownButtonFormField<String>(
          key: const Key('breakdown_type_dropdown'),
          initialValue: value,
          isExpanded: true,
          decoration: InputDecoration(
            isDense: true,
            hintText: isAr ? 'اختر نوع العطل…' : 'Select breakdown type…',
            errorText: errorText,
          ),
          items: kBreakdownTypes
              .map(
                (opt) => DropdownMenuItem<String>(
                  value: opt.code,
                  child: Text(opt.label(isAr), style: AppText.body(context)),
                ),
              )
              .toList(),
          onChanged: onChanged,
        ),
      ],
    );
  }
}

/// Multi-select "نوع العطل" / "Failure categories" field backed by [showAppSheet].
class FailureCategorySelector extends StatelessWidget {
  final List<String> selected;
  final ValueChanged<List<String>> onChanged;
  final String? errorText;
  final bool required;

  const FailureCategorySelector({
    super.key,
    required this.selected,
    required this.onChanged,
    this.errorText,
    this.required = false,
  });

  Future<void> _openPicker(BuildContext context) async {
    final isAr = context.isArabic;
    final draft = Set<String>.from(selected);

    final result = await showAppSheet<List<String>>(
      context,
      title: isAr ? 'نوع العطل' : 'Failure categories',
      body: (sheetCtx) => StatefulBuilder(
        builder: (ctx, setSheetState) {
          final colors = CmmsColors.of(ctx);
          return Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final cat in kFailureCategories) ...[
                CheckboxListTile(
                  key: Key('cat_option_${cat.code}'),
                  value: draft.contains(cat.code),
                  onChanged: (checked) {
                    setSheetState(() {
                      if (checked == true) {
                        draft.add(cat.code);
                      } else {
                        draft.remove(cat.code);
                      }
                    });
                  },
                  secondary: Icon(
                    cat.icon,
                    color: draft.contains(cat.code)
                        ? colors.brand
                        : colors.inkMuted,
                  ),
                  title: Text(
                    cat.label(isAr),
                    style: AppText.body(ctx).copyWith(
                      fontWeight: draft.contains(cat.code)
                          ? FontWeight.w700
                          : FontWeight.w500,
                    ),
                  ),
                  controlAffinity: ListTileControlAffinity.trailing,
                  activeColor: colors.brand,
                  shape: RoundedRectangleBorder(
                    borderRadius: AppRadius.smAll,
                  ),
                ),
              ],
            ],
          );
        },
      ),
      actions: [
        AppButton.outline(
          label: isAr ? 'إلغاء' : 'Cancel',
          onPressed: () => Navigator.of(context).pop(),
        ),
        AppButton.primary(
          key: const Key('categories_sheet_confirm_btn'),
          label: isAr ? 'تأكيد' : 'Confirm',
          onPressed: () => Navigator.of(context).pop(
            kFailureCategories
                .where((c) => draft.contains(c.code))
                .map((c) => c.code)
                .toList(),
          ),
        ),
      ],
    );

    if (result != null) {
      onChanged(result);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isAr = context.isArabic;
    final colors = CmmsColors.of(context);
    final hasError = errorText != null && errorText!.isNotEmpty;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Text(
              isAr ? 'نوع العطل' : 'Failure categories',
              style: AppText.label(context).copyWith(
                color: colors.ink,
                fontWeight: FontWeight.w700,
              ),
            ),
            if (required) ...[
              const SizedBox(width: 4),
              Text(
                '*',
                style: AppText.label(context).copyWith(
                  color: colors.danger,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ],
          ],
        ),
        const SizedBox(height: AppSpace.xs),
        InkWell(
          key: const Key('create_request_categories_btn'),
          borderRadius: AppRadius.mdAll,
          onTap: () => _openPicker(context),
          child: Container(
            padding: const EdgeInsets.symmetric(
              horizontal: AppSpace.sm + 4,
              vertical: AppSpace.sm + 2,
            ),
            decoration: BoxDecoration(
              color: colors.surface,
              borderRadius: AppRadius.mdAll,
              border: Border.all(
                color: hasError ? colors.danger : colors.border,
              ),
            ),
            child: Row(
              children: [
                Icon(
                  Icons.category_outlined,
                  size: 20,
                  color: hasError ? colors.danger : colors.brand,
                ),
                const SizedBox(width: AppSpace.sm),
                Expanded(
                  child: selected.isEmpty
                      ? Text(
                          isAr
                              ? 'اختر نوع العطل (متعدد)'
                              : 'Select failure categories',
                          style: AppText.body(context).copyWith(
                            color: colors.inkMuted,
                          ),
                        )
                      : Wrap(
                          spacing: AppSpace.xs,
                          runSpacing: AppSpace.xs,
                          children: [
                            for (final code in selected)
                              if (failureCategoryByCode(code) case final meta?)
                                Chip(
                                  avatar: Icon(
                                    meta.icon,
                                    size: 14,
                                    color: colors.brand,
                                  ),
                                  label: Text(
                                    meta.label(isAr),
                                    style: AppText.caption(context).copyWith(
                                      color: colors.ink,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                  backgroundColor:
                                      colors.brand.withValues(alpha: 0.1),
                                  side: BorderSide.none,
                                  visualDensity: VisualDensity.compact,
                                  materialTapTargetSize:
                                      MaterialTapTargetSize.shrinkWrap,
                                ),
                          ],
                        ),
                ),
                Icon(
                  Icons.keyboard_arrow_down_rounded,
                  color: colors.inkMuted,
                ),
              ],
            ),
          ),
        ),
        if (hasError) ...[
          const SizedBox(height: AppSpace.xs),
          Text(
            errorText!,
            style: AppText.caption(context).copyWith(
              color: colors.danger,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ],
    );
  }
}
