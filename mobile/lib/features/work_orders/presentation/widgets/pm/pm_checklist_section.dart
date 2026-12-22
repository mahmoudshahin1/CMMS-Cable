import 'package:flutter/material.dart';
import '../../../../../core/design/cmms_colors.dart';

import '../../../../../core/localization/app_strings.dart';
import '../../../../../core/widgets/c_kit.dart';
import '../../../data/pm_repository.dart';
import 'pm_item_tile.dart';

enum PmChecklistFilter { all, incomplete, requiredOnly, exceptions }

class PmChecklistSection extends StatefulWidget {
  final String workOrderId;
  final String templateId;
  final bool enabled;
  final ValueChanged<bool>? onCompletionChanged;

  /// Optional overrides for widget tests (skips Hive/Supabase I/O).
  final List<PmItem>? initialItems;
  final Map<String, PmReading>? initialReadings;
  final PmRepository? repository;

  const PmChecklistSection({
    super.key,
    required this.workOrderId,
    required this.templateId,
    required this.enabled,
    this.onCompletionChanged,
    this.initialItems,
    this.initialReadings,
    this.repository,
  });

  @override
  State<PmChecklistSection> createState() => _PmChecklistSectionState();
}

class _PmChecklistSectionState extends State<PmChecklistSection> {
  late final PmRepository _repo;
  List<PmItem> _allItems = const [];
  Map<String, PmReading> _readings = {};

  List<PmItem> get _items => pmItemsFor(_allItems, _readings);
  bool _loading = true;
  PmChecklistFilter _filter = PmChecklistFilter.all;

  @override
  void initState() {
    super.initState();
    _repo = widget.repository ?? PmRepository();
    if (widget.initialItems != null) {
      _allItems = widget.initialItems!;
      _readings = Map<String, PmReading>.from(widget.initialReadings ?? {});
      _loading = false;
      WidgetsBinding.instance.addPostFrameCallback((_) => _notifyCompletion());
    } else {
      _load();
    }
  }

  Future<void> _load() async {
    final cachedItems = await _repo.getCachedItems(widget.templateId);
    final cachedReadings = await _repo.getCachedReadings(widget.workOrderId);
    if (mounted && cachedItems.isNotEmpty) {
      setState(() {
        _allItems = cachedItems;
        _readings = cachedReadings;
        _loading = false;
      });
      _notifyCompletion();
    }

    final freshItems = await _repo.fetchTemplateItems(widget.templateId);
    final freshReadings = await _repo.fetchReadings(widget.workOrderId);
    if (!mounted) return;
    setState(() {
      _allItems = freshItems;
      _readings = {...cachedReadings, ...freshReadings};
      _loading = false;
    });
    _notifyCompletion();
  }

  void _notifyCompletion() {
    widget.onCompletionChanged?.call(isPmChecklistComplete(_items, _readings));
  }

  Future<void> _onReadingSaved(PmReading reading) async {
    setState(() {
      _readings = Map<String, PmReading>.from(_readings)
        ..[reading.itemId] = reading;
    });
    _notifyCompletion();
    if (widget.initialItems == null) {
      await _repo.saveReading(reading, _readings);
    }
  }

  List<PmItem> get _filteredItems {
    switch (_filter) {
      case PmChecklistFilter.all:
        return _items;
      case PmChecklistFilter.incomplete:
        return _items.where((i) => !_readings.containsKey(i.id)).toList();
      case PmChecklistFilter.requiredOnly:
        return _items.where((i) => i.isRequired).toList();
      case PmChecklistFilter.exceptions:
        return _items
            .where((i) => _readings[i.id]?.isException == true)
            .toList();
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 16),
        child: Center(child: CircularProgressIndicator(strokeWidth: 2.5)),
      );
    }

    if (_items.isEmpty) {
      return Text(
        context.isArabic
            ? 'مفيش بنود فحص في الخطة دي.'
            : 'This plan has no checks.',
        style: TextStyle(color: cMutedColor(context), fontSize: 12.5),
      );
    }

    final isAr = context.isArabic;
    final prog = pmProgress(_items, _readings);
    final ratio = prog.total == 0 ? 0.0 : prog.done / prog.total;
    final exceptionCount = _readings.values.where((r) => r.isException).length;
    final visible = _filteredItems;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Progress header
        Row(
          children: [
            Text(
              '${prog.done}/${prog.total}',
              style: TextStyle(
                color: cTitleColor(context),
                fontSize: 15,
                fontWeight: FontWeight.w900,
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: ClipRRect(
                borderRadius: BorderRadius.circular(999),
                child: LinearProgressIndicator(
                  value: ratio,
                  minHeight: 8,
                  backgroundColor: cMutedColor(context).withValues(alpha: 0.20),
                  color: exceptionCount > 0 ? CmmsColors.of(context).danger : CmmsColors.of(context).success,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),

        // Filter chips
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              CChip(
                label: isAr ? 'الكل' : 'All',
                selected: _filter == PmChecklistFilter.all,
                onTap: () => setState(() => _filter = PmChecklistFilter.all),
              ),
              const SizedBox(width: 6),
              CChip(
                label: isAr ? 'غير مكتمل' : 'Not done',
                selected: _filter == PmChecklistFilter.incomplete,
                onTap: () =>
                    setState(() => _filter = PmChecklistFilter.incomplete),
              ),
              const SizedBox(width: 6),
              CChip(
                label: isAr ? 'إجباري' : 'Required',
                selected: _filter == PmChecklistFilter.requiredOnly,
                onTap: () =>
                    setState(() => _filter = PmChecklistFilter.requiredOnly),
              ),
              const SizedBox(width: 6),
              CChip(
                label: [
                  isAr ? 'استثناءات' : 'Out of limits',
                  if (exceptionCount > 0) '($exceptionCount)',
                ].join(' '),
                selected: _filter == PmChecklistFilter.exceptions,
                onTap: () =>
                    setState(() => _filter = PmChecklistFilter.exceptions),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),

        if (visible.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 12),
            child: Text(
              isAr ? 'مفيش بنود هنا.' : 'Nothing here.',
              textAlign: TextAlign.center,
              style: TextStyle(color: cMutedColor(context), fontSize: 12.5),
            ),
          )
        else
          for (final item in visible)
            PmItemTile(
              key: ValueKey('pm_tile_${item.id}'),
              item: item,
              reading: _readings[item.id],
              workOrderId: widget.workOrderId,
              enabled: widget.enabled,
              onSaved: _onReadingSaved,
            ),
      ],
    );
  }
}
