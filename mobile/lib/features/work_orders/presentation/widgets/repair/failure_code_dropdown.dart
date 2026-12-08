import 'package:flutter/material.dart';

import '../../../../../core/di/service_locator.dart';
import '../../../../../core/design/app_typography.dart';
import '../../../../../core/design/cmms_colors.dart';
import '../../../../../core/design/components/components.dart';
import '../../../../../core/design/tokens.dart';
import '../../../../../core/localization/app_strings.dart';
import '../../../data/failure_codes_repository.dart';

/// Filters [codes] to those matching any category in [categories].
/// Returns all [codes] unchanged when [categories] is empty.
List<FailureCode> filterFailureCodesByCategories(
  List<FailureCode> codes,
  List<String> categories,
) {
  if (categories.isEmpty) return codes;
  return codes.where((c) => categories.contains(c.category)).toList();
}

/// Searchable failure-code selector placed in repair section ① above root cause.
/// Displays Arabic/English name with the code in LTR direction.
class FailureCodeDropdown extends StatefulWidget {
  final String? selectedCode;
  final bool enabled;
  final ValueChanged<FailureCode> onSelected;
  final FailureCodesRepository? repository;
  final List<String> categoryFilter;

  const FailureCodeDropdown({
    super.key,
    required this.selectedCode,
    required this.enabled,
    required this.onSelected,
    this.repository,
    this.categoryFilter = const [],
  });

  @override
  State<FailureCodeDropdown> createState() => _FailureCodeDropdownState();
}

class _FailureCodeDropdownState extends State<FailureCodeDropdown> {
  List<FailureCode> _codes = FailureCodesRepository.defaults;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final repo = widget.repository ??
        (getIt.isRegistered<FailureCodesRepository>()
            ? getIt<FailureCodesRepository>()
            : null);
    if (repo == null) return;
    final fetched = await repo.getAll(refresh: true);
    if (mounted && fetched.isNotEmpty) {
      setState(() => _codes = fetched);
    }
  }

  FailureCode? get _current {
    if (widget.selectedCode == null) return null;
    for (final c in _codes) {
      if (c.code == widget.selectedCode) return c;
    }
    return FailureCodesRepository.findDefaultByCode(widget.selectedCode);
  }

  Future<void> _openPicker() async {
    if (!widget.enabled) return;
    final visibleCodes = filterFailureCodesByCategories(
      _codes,
      widget.categoryFilter,
    );
    final picked = await showModalBottomSheet<FailureCode>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => _FailureCodePickerSheet(
        codes: visibleCodes,
        selectedCode: widget.selectedCode,
      ),
    );
    if (picked != null) {
      widget.onSelected(picked);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = CmmsColors.of(context);
    final selected = _current;
    final isAr = context.isArabic;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          context.tr('fc_label'),
          style: AppText.caption(context).copyWith(
            color: colors.inkMuted,
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: AppSpace.xs + 2),
        Material(
          color: colors.surfaceAlt,
          borderRadius: AppRadius.mdAll,
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            key: const Key('cwo_failure_code_selector'),
            onTap: widget.enabled ? _openPicker : null,
            child: Container(
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpace.md,
                vertical: AppSpace.sm + 4,
              ),
              decoration: BoxDecoration(
                borderRadius: AppRadius.mdAll,
                border: Border.all(color: colors.border),
              ),
              child: Row(
                children: [
                  Icon(
                    Icons.troubleshoot_rounded,
                    color: colors.brand,
                    size: 20,
                  ),
                  const SizedBox(width: AppSpace.sm + 2),
                  Expanded(
                    child: selected == null
                        ? Text(
                            context.tr('fc_hint'),
                            style: AppText.body(context).copyWith(
                              color: colors.inkMuted,
                            ),
                          )
                        : Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                selected.label(isAr),
                                style: AppText.label(context).copyWith(
                                  color: colors.ink,
                                  fontSize: 14,
                                ),
                              ),
                              Text(
                                selected.code,
                                textDirection: TextDirection.ltr,
                                style: AppText.caption(context).copyWith(
                                  color: colors.inkMuted,
                                ),
                              ),
                            ],
                          ),
                  ),
                  if (widget.enabled)
                    Icon(
                      Icons.keyboard_arrow_down_rounded,
                      color: colors.inkMuted,
                    ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _FailureCodePickerSheet extends StatefulWidget {
  final List<FailureCode> codes;
  final String? selectedCode;

  const _FailureCodePickerSheet({
    required this.codes,
    required this.selectedCode,
  });

  @override
  State<_FailureCodePickerSheet> createState() =>
      _FailureCodePickerSheetState();
}

class _FailureCodePickerSheetState extends State<_FailureCodePickerSheet> {
  String _query = '';

  @override
  Widget build(BuildContext context) {
    final colors = CmmsColors.of(context);
    final isAr = context.isArabic;
    final q = _query.trim().toLowerCase();
    final filtered = q.isEmpty
        ? widget.codes
        : widget.codes.where((c) {
            return c.code.toLowerCase().contains(q) ||
                c.nameAr.toLowerCase().contains(q) ||
                c.nameEn.toLowerCase().contains(q);
          }).toList();

    return AppSheet(
      title: context.tr('fc_sheet_title'),
      body: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextField(
            onChanged: (v) => setState(() => _query = v),
            decoration: InputDecoration(
              hintText: context.tr('fc_search_hint'),
              prefixIcon: const Icon(Icons.search_rounded),
            ),
          ),
          const SizedBox(height: AppSpace.md),
          for (int i = 0; i < filtered.length; i++) ...[
            if (i > 0) const SizedBox(height: AppSpace.sm),
            _buildCodeRow(context, colors, filtered[i], isAr),
          ],
        ],
      ),
    );
  }

  Widget _buildCodeRow(
    BuildContext context,
    CmmsColors colors,
    FailureCode item,
    bool isAr,
  ) {
    final isSelected = item.code == widget.selectedCode;
    return Material(
      color: isSelected
          ? colors.brand.withValues(alpha: 0.12)
          : colors.surfaceAlt,
      borderRadius: AppRadius.mdAll,
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => Navigator.of(context).pop(item),
        child: Container(
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpace.sm + 6,
            vertical: AppSpace.sm + 4,
          ),
          decoration: BoxDecoration(
            borderRadius: AppRadius.mdAll,
            border: Border.all(
              color: isSelected ? colors.brand : colors.border,
              width: isSelected ? 1.4 : 1,
            ),
          ),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      item.label(isAr),
                      style: AppText.label(context).copyWith(
                        color: colors.ink,
                        fontSize: 14,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      item.code,
                      textDirection: TextDirection.ltr,
                      style: AppText.caption(context).copyWith(
                        color: colors.inkMuted,
                      ),
                    ),
                  ],
                ),
              ),
              if (isSelected)
                Icon(
                  Icons.check_circle_rounded,
                  color: colors.brand,
                  size: 20,
                ),
            ],
          ),
        ),
      ),
    );
  }
}
