import 'package:flutter/material.dart';

import '../../../../../core/di/service_locator.dart';
import '../../../../../core/localization/app_strings.dart';
import '../../../../../core/theme/c_palette.dart';
import '../../../../../core/widgets/c_kit.dart';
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
    barrierColor: Colors.black.withValues(alpha: 0.45),
    builder: (ctx) => FractionallySizedBox(
      heightFactor: 0.92,
      child: SparePartsPickerSheet(
        machineId: machineId,
        catalogRepository: repo,
      ),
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
    final byId = _byId;
    final validationError = _selection.validate(byId);
    final filtered = widget.catalogRepository.search(
      _allParts,
      _query,
      bomPartIds: _bomIds,
    );
    final bomParts = filtered.where((p) => _bomIds.contains(p.id)).toList();
    final otherParts = filtered.where((p) => !_bomIds.contains(p.id)).toList();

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
                    _confirmStep
                        ? context.tr('parts_confirm_title')
                        : context.tr('parts_picker_title'),
                    style: TextStyle(
                      color: cTitleColor(context),
                      fontSize: 18,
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
          if (!_confirmStep) ...[
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
              child: TextField(
                controller: _searchController,
                onChanged: (v) => setState(() => _query = v),
                decoration: cInputDecoration(
                  context,
                  hint: context.tr('parts_search_hint'),
                  prefixIcon: Icons.search_rounded,
                ),
              ),
            ),
            Expanded(
              child: _loading
                  ? const Center(child: CircularProgressIndicator())
                  : filtered.isEmpty
                  ? Center(
                      child: Text(
                        context.tr('parts_empty_catalog'),
                        style: TextStyle(
                          color: cMutedColor(context),
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    )
                  : ListView(
                      padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
                      children: [
                        if (bomParts.isNotEmpty) ...[
                          CSectionTitle(context.tr('parts_section_bom')),
                          const SizedBox(height: 8),
                          for (final p in bomParts)
                            PartsPickerRow(
                              part: p,
                              selected: _selection.contains(p.id),
                              quantity: _selection.qtyById[p.id] ?? 1.0,
                              overStock: _selection.isOverStock(p),
                              onToggle: () =>
                                  setState(() => _selection.toggle(p)),
                              onQtyChanged: (q) =>
                                  setState(() => _selection.setQty(p.id, q)),
                            ),
                          const SizedBox(height: 12),
                        ],
                        if (otherParts.isNotEmpty) ...[
                          CSectionTitle(context.tr('parts_section_all')),
                          const SizedBox(height: 8),
                          for (final p in otherParts)
                            PartsPickerRow(
                              part: p,
                              selected: _selection.contains(p.id),
                              quantity: _selection.qtyById[p.id] ?? 1.0,
                              overStock: _selection.isOverStock(p),
                              onToggle: () =>
                                  setState(() => _selection.toggle(p)),
                              onQtyChanged: (q) =>
                                  setState(() => _selection.setQty(p.id, q)),
                            ),
                        ],
                      ],
                    ),
            ),
          ] else ...[
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(20, 6, 20, 20),
                children: [
                  Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: CPalette.medium.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: Text(
                      context.tr('parts_confirm_body'),
                      style: TextStyle(
                        color: cTitleColor(context),
                        fontSize: 13.5,
                        height: 1.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  const SizedBox(height: 14),
                  for (final item in _selection.toItems(byId))
                    CCard(
                      margin: const EdgeInsets.only(bottom: 10),
                      padding: const EdgeInsets.all(14),
                      child: Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  item.part.name,
                                  style: TextStyle(
                                    color: cTitleColor(context),
                                    fontSize: 14,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                                Text(
                                  item.part.code,
                                  textDirection: TextDirection.ltr,
                                  style: TextStyle(
                                    color: cMutedColor(context),
                                    fontSize: 12,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          CStatusPill(
                            label:
                                '× ${_formatQty(item.qty)} ${localizedUnit(context, item.part.unit)}',
                            color: _selection.isOverStock(item.part)
                                ? CPalette.critical
                                : CPalette.blue,
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
          ],
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 10, 20, 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (!_confirmStep &&
                      validationError != null &&
                      _selection.count > 0) ...[
                    Text(
                      context.tr(validationError),
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        color: CPalette.critical,
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 8),
                  ],
                  if (!_confirmStep)
                    CGradientButton(
                      key: const Key('parts_picker_submit_btn'),
                      label: context.trArgs('parts_add_count_btn', {
                        'n': '${_selection.count}',
                      }),
                      onPressed: validationError == null
                          ? () => setState(() => _confirmStep = true)
                          : null,
                    )
                  else
                    Row(
                      children: [
                        Expanded(
                          child: CSoftButton(
                            label: context.tr('c_cancel'),
                            onPressed: () =>
                                setState(() => _confirmStep = false),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          flex: 2,
                          child: CGradientButton(
                            key: const Key('parts_picker_confirm_btn'),
                            label: context.tr('parts_confirm_btn'),
                            onPressed: () => Navigator.of(
                              context,
                            ).pop(_selection.toItems(byId)),
                          ),
                        ),
                      ],
                    ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
