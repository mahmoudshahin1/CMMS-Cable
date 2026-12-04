import 'package:flutter/material.dart';

import '../../../../../core/di/service_locator.dart';
import '../../../../../core/design/app_typography.dart';
import '../../../../../core/design/cmms_colors.dart';
import '../../../../../core/design/components/components.dart';
import '../../../../../core/design/tokens.dart';
import '../../../../../core/localization/app_strings.dart';
import '../../../data/spare_parts_catalog_repository.dart';
import '../../../domain/models/catalog_part.dart';
import 'localized_unit.dart';
import 'parts_picker_row.dart';
import 'parts_selection.dart';

Future<List<({CatalogPart part, double qty})>?> showSparePartsPicker(
  BuildContext context, {
  required String machineId,
  SparePartsCatalogRepository? catalogRepository,
}) {
  final repo = catalogRepository ??
      (getIt.isRegistered<SparePartsCatalogRepository>()
          ? getIt<SparePartsCatalogRepository>()
          : SparePartsCatalogRepository());

  return showModalBottomSheet<List<({CatalogPart part, double qty})>>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Colors.transparent,
    builder: (ctx) => SparePartsPickerSheet(
      machineId: machineId,
      catalogRepository: repo,
    ),
  );
}

class SparePartsPickerSheet extends StatefulWidget {
  final String machineId;
  final SparePartsCatalogRepository catalogRepository;

  const SparePartsPickerSheet({
    super.key,
    required this.machineId,
    required this.catalogRepository,
  });

  @override
  State<SparePartsPickerSheet> createState() => _SparePartsPickerSheetState();
}

class _SparePartsPickerSheetState extends State<SparePartsPickerSheet> {
  final _searchController = TextEditingController();
  final _selection = PartsSelection();

  List<CatalogPart> _allParts = const [];
  Set<String> _bomIds = const {};
  bool _loading = true;
  bool _confirmStep = false;
  String _query = '';

  @override
  void initState() {
    super.initState();
    _loadCatalog();
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _loadCatalog() async {
    final parts = await widget.catalogRepository.getAll(refresh: true);
    final bom = await widget.catalogRepository.bomPartIdsForMachine(
      widget.machineId,
    );
    if (!mounted) return;
    setState(() {
      _allParts = parts;
      _bomIds = bom.toSet();
      _loading = false;
    });
  }

  Map<String, CatalogPart> get _byId => {
    for (final p in _allParts) p.id: p,
  };

  String _formatQty(double v) =>
      v == v.truncateToDouble() ? v.toInt().toString() : v.toString();

  @override
  Widget build(BuildContext context) {
    final colors = CmmsColors.of(context);
    final byId = _byId;
    final validationError = _selection.validate(byId);
    final filtered = widget.catalogRepository.search(
      _allParts,
      _query,
      bomPartIds: _bomIds,
    );
    final bomParts = filtered.where((p) => _bomIds.contains(p.id)).toList();
    final otherParts = filtered.where((p) => !_bomIds.contains(p.id)).toList();

    return AppSheet(
      title: _confirmStep
          ? context.tr('parts_confirm_title')
          : context.tr('parts_picker_title'),
      body: !_confirmStep
          ? Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                TextField(
                  controller: _searchController,
                  onChanged: (v) => setState(() => _query = v),
                  decoration: InputDecoration(
                    hintText: context.tr('parts_search_hint'),
                    prefixIcon: const Icon(Icons.search_rounded),
                  ),
                ),
                const SizedBox(height: AppSpace.md),
                if (_loading)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: AppSpace.xl),
                    child: Center(child: CircularProgressIndicator()),
                  )
                else if (filtered.isEmpty)
                  EmptyView(
                    icon: Icons.inventory_2_outlined,
                    title: context.tr('parts_empty_catalog'),
                  )
                else ...[
                  if (bomParts.isNotEmpty) ...[
                    SectionHeader(title: context.tr('parts_section_bom')),
                    const SizedBox(height: AppSpace.sm),
                    for (final p in bomParts)
                      PartsPickerRow(
                        part: p,
                        selected: _selection.contains(p.id),
                        quantity: _selection.qtyById[p.id] ?? 1.0,
                        overStock: _selection.isOverStock(p),
                        onToggle: () => setState(() => _selection.toggle(p)),
                        onQtyChanged: (q) =>
                            setState(() => _selection.setQty(p.id, q)),
                      ),
                    const SizedBox(height: AppSpace.md),
                  ],
                  if (otherParts.isNotEmpty) ...[
                    SectionHeader(title: context.tr('parts_section_all')),
                    const SizedBox(height: AppSpace.sm),
                    for (final p in otherParts)
                      PartsPickerRow(
                        part: p,
                        selected: _selection.contains(p.id),
                        quantity: _selection.qtyById[p.id] ?? 1.0,
                        overStock: _selection.isOverStock(p),
                        onToggle: () => setState(() => _selection.toggle(p)),
                        onQtyChanged: (q) =>
                            setState(() => _selection.setQty(p.id, q)),
                      ),
                  ],
                ],
              ],
            )
          : Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Container(
                  padding: const EdgeInsets.all(AppSpace.sm + 4),
                  decoration: BoxDecoration(
                    color: colors.warning.withValues(alpha: 0.12),
                    borderRadius: AppRadius.mdAll,
                    border: Border.all(
                      color: colors.warning.withValues(alpha: 0.35),
                    ),
                  ),
                  child: Text(
                    context.tr('parts_confirm_body'),
                    style: AppText.body(context).copyWith(
                      color: colors.ink,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                const SizedBox(height: AppSpace.md),
                for (final item in _selection.toItems(byId))
                  Padding(
                    padding: const EdgeInsets.only(bottom: AppSpace.sm),
                    child: AppCard(
                      padding: const EdgeInsets.all(AppSpace.sm + 4),
                      child: Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  item.part.name,
                                  style: AppText.label(context).copyWith(
                                    color: colors.ink,
                                    fontSize: 14,
                                  ),
                                ),
                                Text(
                                  item.part.code,
                                  textDirection: TextDirection.ltr,
                                  style: AppText.caption(context).copyWith(
                                    color: colors.inkMuted,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          StatusChip(
                            label:
                                '× ${_formatQty(item.qty)} ${localizedUnit(context, item.part.unit)}',
                            bg: (_selection.isOverStock(item.part)
                                    ? colors.danger
                                    : colors.brand)
                                .withValues(alpha: 0.14),
                            fg: _selection.isOverStock(item.part)
                                ? colors.danger
                                : colors.brand,
                            icon: Icons.inventory_2_outlined,
                          ),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
      actions: [
        if (!_confirmStep)
          Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (validationError != null && _selection.count > 0) ...[
                Text(
                  context.tr(validationError),
                  textAlign: TextAlign.center,
                  style: AppText.caption(context).copyWith(
                    color: colors.danger,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: AppSpace.sm),
              ],
              AppButton.primary(
                key: const Key('parts_picker_submit_btn'),
                label: context.trArgs('parts_add_count_btn', {
                  'n': '${_selection.count}',
                }),
                onPressed: validationError == null
                    ? () => setState(() => _confirmStep = true)
                    : null,
              ),
            ],
          )
        else ...[
          AppButton.tonal(
            label: context.tr('c_cancel'),
            onPressed: () => setState(() => _confirmStep = false),
          ),
          AppButton.primary(
            key: const Key('parts_picker_confirm_btn'),
            label: context.tr('parts_confirm_btn'),
            onPressed: () =>
                Navigator.of(context).pop(_selection.toItems(byId)),
          ),
        ],
      ],
    );
  }
}
