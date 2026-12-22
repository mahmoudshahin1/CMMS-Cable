import 'package:flutter/material.dart';

import '../../../../core/design/app_typography.dart';
import '../../../../core/design/cmms_colors.dart';
import '../../../../core/design/components/components.dart';
import '../../../../core/design/tokens.dart';
import '../../../../core/errors/friendly_error.dart';
import '../../../../core/localization/app_strings.dart';
import '../../data/stock_repository.dart';

/// What is in the store and where, with the parts that are running out first.
class StockScreen extends StatefulWidget {
  final StockRepository repository;
  const StockScreen({super.key, this.repository = const StockRepository()});

  @override
  State<StockScreen> createState() => _StockScreenState();
}

class _StockScreenState extends State<StockScreen> {
  List<StockPart>? _parts;
  Object? _error;
  String _query = '';
  bool _lowOnly = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final parts = await widget.repository.parts();
      if (mounted) setState(() => (_parts = parts, _error = null));
    } catch (e) {
      if (mounted) setState(() => _error = e);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isAr = context.isArabic;
    final colors = CmmsColors.of(context);
    final all = _parts ?? const <StockPart>[];
    final q = _query.trim().toLowerCase();
    final shown = [
      for (final p in all)
        if ((!_lowOnly || p.low) && (q.isEmpty || '${p.code} ${p.name} ${p.location}'.toLowerCase().contains(q))) p,
    ]..sort((a, b) => a.low == b.low ? a.name.compareTo(b.name) : (a.low ? -1 : 1));
    return Scaffold(
      backgroundColor: colors.bg,
      body: Column(children: [
        ScreenHeader.compact(title: isAr ? 'المخزن' : 'Store'),
        Padding(
          padding: const EdgeInsets.all(AppSpace.sm),
          child: AppSearchField(
            hintText: isAr ? 'دوّر بالكود أو الاسم أو الرف' : 'Search by code, name or shelf',
            onChanged: (v) => setState(() => _query = v),
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: AppSpace.sm),
          child: SegmentedTabs<bool>(
            selected: _lowOnly,
            onChanged: (v) => setState(() => _lowOnly = v),
            items: [
              SegmentedTabItem(value: false, label: isAr ? 'الكل' : 'All', count: all.length),
              SegmentedTabItem(value: true, label: isAr ? 'قربت تخلص' : 'Running out', count: all.where((p) => p.low).length),
            ],
          ),
        ),
        Expanded(
          child: _parts == null
              ? _error == null
                  ? const LoadingView()
                  : ErrorView(message: friendlyError(_error!, isAr), onRetry: _load)
              : shown.isEmpty
                  ? EmptyView(icon: Icons.inventory_2_outlined, title: isAr ? 'مفيش قطع هنا' : 'No parts here')
                  : RefreshIndicator(
                      onRefresh: _load,
                      child: ListView.separated(
                        padding: const EdgeInsets.fromLTRB(AppSpace.sm, AppSpace.sm, AppSpace.sm, AppSpace.xl),
                        itemCount: shown.length,
                        separatorBuilder: (_, __) => const SizedBox(height: AppSpace.xs),
                        itemBuilder: (_, i) {
                          final p = shown[i];
                          final tone = p.out ? colors.danger : p.low ? colors.warning : colors.brand;
                          return RecordRow(
                            code: p.code,
                            icon: IsoIcons.parts,
                            accentColor: tone,
                            title: p.name,
                            subtitle: p.location.isEmpty ? null : '${isAr ? 'الرف' : 'Shelf'}: ${p.location}',
                            trailing: Text(
                              p.out ? (isAr ? 'خلصت' : 'None') : p.onHand.toString().replaceFirst(RegExp(r'\.0$'), ''),
                              style: AppText.heading(context, color: p.low ? tone : null),
                            ),
                          );
                        },
                      ),
                    ),
        ),
      ]),
    );
  }
}
