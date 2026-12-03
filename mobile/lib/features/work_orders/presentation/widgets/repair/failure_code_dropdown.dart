import 'package:flutter/material.dart';

import '../../../../../core/di/service_locator.dart';
import '../../../../../core/localization/app_strings.dart';
import '../../../../../core/theme/c_palette.dart';
import '../../../../../core/widgets/c_kit.dart';
import '../../../data/failure_codes_repository.dart';

/// Searchable failure-code selector placed in repair section ① above root cause.
/// Displays Arabic/English name with the code in LTR direction.
class FailureCodeDropdown extends StatefulWidget {
  final String? selectedCode;
  final bool enabled;
  final ValueChanged<FailureCode> onSelected;
  final FailureCodesRepository? repository;

  const FailureCodeDropdown({
    super.key,
    required this.selectedCode,
    required this.enabled,
    required this.onSelected,
    this.repository,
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
    final picked = await showModalBottomSheet<FailureCode>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      barrierColor: Colors.black.withValues(alpha: 0.45),
      builder: (ctx) => FractionallySizedBox(
        heightFactor: 0.80,
        child: _FailureCodePickerSheet(
          codes: _codes,
          selectedCode: widget.selectedCode,
        ),
      ),
    );
    if (picked != null) {
      widget.onSelected(picked);
    }
  }

  @override
  Widget build(BuildContext context) {
    final selected = _current;
    final isAr = context.isArabic;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          context.tr('fc_label'),
          style: TextStyle(
            color: cMutedColor(context),
            fontSize: 12,
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: 6),
        Material(
          color: cFieldColor(context),
          borderRadius: BorderRadius.circular(16),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            key: const Key('cwo_failure_code_selector'),
            onTap: widget.enabled ? _openPicker : null,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
              child: Row(
                children: [
                  const Icon(
                    Icons.troubleshoot_rounded,
                    color: CPalette.sky,
                    size: 20,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: selected == null
                        ? Text(
                            context.tr('fc_hint'),
                            style: TextStyle(
                              color: cMutedColor(context),
                              fontSize: 13.5,
                            ),
                          )
                        : Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                selected.label(isAr),
                                style: TextStyle(
                                  color: cTitleColor(context),
                                  fontSize: 14,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                              Text(
                                selected.code,
                                textDirection: TextDirection.ltr,
                                style: TextStyle(
                                  color: cMutedColor(context),
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ],
                          ),
                  ),
                  if (widget.enabled)
                    Icon(
                      Icons.keyboard_arrow_down_rounded,
                      color: cMutedColor(context),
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
    final isAr = context.isArabic;
    final q = _query.trim().toLowerCase();
    final filtered = q.isEmpty
        ? widget.codes
        : widget.codes.where((c) {
            return c.code.toLowerCase().contains(q) ||
                c.nameAr.toLowerCase().contains(q) ||
                c.nameEn.toLowerCase().contains(q);
          }).toList();

    return Container(
      decoration: BoxDecoration(
        color: cCardColor(context),
        borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
      ),
      child: Column(
        children: [
          const SizedBox(height: 10),
          Container(
            width: 44,
            height: 5,
            decoration: BoxDecoration(
              color: const Color(0xFFD5DEEC),
              borderRadius: BorderRadius.circular(3),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 14, 20, 10),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    context.tr('fc_sheet_title'),
                    style: TextStyle(
                      color: cTitleColor(context),
                      fontSize: 17,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                ),
                IconButton(
                  onPressed: () => Navigator.of(context).pop(),
                  icon: const Icon(Icons.close_rounded),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
            child: TextField(
              onChanged: (v) => setState(() => _query = v),
              decoration: cInputDecoration(
                context,
                hint: context.tr('fc_search_hint'),
                prefixIcon: Icons.search_rounded,
              ),
            ),
          ),
          Expanded(
            child: ListView.builder(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
              itemCount: filtered.length,
              itemBuilder: (_, i) {
                final item = filtered[i];
                final isSelected = item.code == widget.selectedCode;
                return Container(
                  margin: const EdgeInsets.only(bottom: 8),
                  decoration: BoxDecoration(
                    color: isSelected
                        ? CPalette.sky.withValues(alpha: 0.14)
                        : cFieldColor(context),
                    borderRadius: BorderRadius.circular(14),
                    border: isSelected
                        ? Border.all(color: CPalette.sky, width: 1.4)
                        : null,
                  ),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(14),
                    onTap: () => Navigator.of(context).pop(item),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 12,
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  item.label(isAr),
                                  style: TextStyle(
                                    color: cTitleColor(context),
                                    fontSize: 14,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  item.code,
                                  textDirection: TextDirection.ltr,
                                  style: TextStyle(
                                    color: cMutedColor(context),
                                    fontSize: 12,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          if (isSelected)
                            const Icon(
                              Icons.check_circle_rounded,
                              color: CPalette.sky,
                              size: 20,
                            ),
                        ],
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}
