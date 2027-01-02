import 'package:flutter/material.dart';

import '../../../../core/design/app_typography.dart';
import '../../../../core/design/cmms_colors.dart';
import '../../../../core/design/components/components.dart';
import '../../../../core/design/tokens.dart';
import '../../../../core/localization/app_strings.dart';
import '../../domain/duration_text.dart';
import '../../domain/models/stop_choices.dart';

/// One button for each choice of the report. It says what was picked and opens the list to pick from.
class ChoiceButtons extends StatelessWidget {
  final List<ChoiceKey> keys;
  final Choices choices;
  final String Function(ChoiceKey key, String value) label;
  final ValueChanged<ChoiceKey> onOpen;
  final ValueChanged<ChoiceKey> onClear;

  /// Null while nothing is picked.
  final VoidCallback? onClearAll;
  const ChoiceButtons({
    super.key,
    required this.keys,
    required this.choices,
    required this.label,
    required this.onOpen,
    required this.onClear,
    this.onClearAll,
  });

  @override
  Widget build(BuildContext context) {
    final colors = CmmsColors.of(context);
    final isAr = context.isArabic;
    return Wrap(spacing: AppSpace.xs, children: [
      for (final key in keys)
        if (choices[key] case final picked)
          FilterChip(
            key: Key('choice_${key.name}'),
            label: Text(
              switch (picked.length) {
                0 => key.short(isAr),
                1 => '${key.short(isAr)}: ${label(key, picked.first)}',
                final n => '${key.short(isAr)} ($n)',
              },
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            selected: picked.isNotEmpty,
            showCheckmark: false,
            onSelected: (_) => onOpen(key),
            onDeleted: () => picked.isEmpty ? onOpen(key) : onClear(key),
            deleteIcon: Icon(
              picked.isEmpty ? Icons.arrow_drop_down_rounded : Icons.close_rounded,
              key: Key('choice_${key.name}_end'),
              size: AppIconSize.sm,
            ),
            deleteButtonTooltipMessage:
                picked.isEmpty ? (isAr ? 'افتح القايمة' : 'Open the list') : (isAr ? 'شيل الاختيار' : 'Remove'),
            selectedColor: colors.brand.withValues(alpha: 0.14),
            backgroundColor: colors.surface,
            side: BorderSide(color: picked.isEmpty ? colors.border : colors.brand),
            labelStyle: AppText.label(context, color: picked.isEmpty ? colors.ink : colors.brand),
          ),
      if (onClearAll case final clear?)
        ActionChip(
          key: const Key('choices_clear'),
          avatar: Icon(Icons.filter_alt_off_rounded, size: AppIconSize.sm, color: colors.danger),
          label: Text(isAr ? 'امسح الاختيارات' : 'Clear the choices'),
          onPressed: clear,
          backgroundColor: colors.surface,
          side: BorderSide(color: colors.border),
          labelStyle: AppText.label(context, color: colors.danger),
        ),
    ]);
  }
}

/// The list of one choice, with a search in it; any number of lines can be ticked, and the page follows at once.
Future<void> showChoiceSheet(
  BuildContext context, {
  required String title,
  required List<ChoiceOption> options,
  required Set<String> picked,
  required ValueChanged<Set<String>> onChanged,
}) =>
    showAppSheet<void>(
      context,
      title: title,
      subtitle: context.isArabic ? 'ممكن تختار أكتر من واحد' : 'You can pick more than one',
      actions: [
        AppButton.primary(
          key: const Key('choice_done'),
          label: context.isArabic ? 'تمام' : 'Done',
          expanded: true,
          onPressed: () => Navigator.of(context).pop(),
        ),
      ],
      body: (_) => _ChoiceList(options: options, picked: picked, onChanged: onChanged),
    );

class _ChoiceList extends StatefulWidget {
  final List<ChoiceOption> options;
  final Set<String> picked;
  final ValueChanged<Set<String>> onChanged;
  const _ChoiceList({required this.options, required this.picked, required this.onChanged});

  @override
  State<_ChoiceList> createState() => _ChoiceListState();
}

class _ChoiceListState extends State<_ChoiceList> {
  /// More lines than this are not looked through by eye; the search finds the rest.
  static const _most = 150;
  final _query = TextEditingController();
  late Set<String> _picked = widget.picked;

  @override
  void dispose() {
    _query.dispose();
    super.dispose();
  }

  void _tick(String value, bool on) {
    setState(() => _picked = {..._picked.where((v) => v != value), if (on) value});
    widget.onChanged(_picked);
  }

  @override
  Widget build(BuildContext context) {
    final colors = CmmsColors.of(context);
    final isAr = context.isArabic;
    final muted = AppText.caption(context, color: colors.inkMuted);
    final words = searchWords(_query.text);
    final found = [
      for (final o in widget.options)
        if (words.isEmpty || words.every(searchable(o.label).contains)) o,
    ];
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
      if (widget.options.length > 6) ...[
        AppSearchField(
          key: const Key('choice_find'),
          controller: _query,
          hintText: isAr ? 'ابحث' : 'Search',
          onChanged: (_) => setState(() {}),
        ),
        const SizedBox(height: AppSpace.xs),
      ],
      for (final o in found.take(_most))
        CheckboxListTile(
          key: Key('pick_${o.value}'),
          value: _picked.contains(o.value),
          onChanged: (on) => _tick(o.value, on ?? false),
          controlAffinity: ListTileControlAffinity.leading,
          contentPadding: EdgeInsets.zero,
          dense: true,
          activeColor: colors.brand,
          title: Text(o.label, style: AppText.body(context, color: o.count == 0 ? colors.inkMuted : colors.ink)),
          secondary: Text('${o.count}', style: muted),
        ),
      if (found.isEmpty)
        Padding(
          padding: const EdgeInsets.all(AppSpace.md),
          child: Text(isAr ? 'مفيش حاجة بالاسم ده.' : 'Nothing by that name.', textAlign: TextAlign.center, style: muted),
        ),
      if (found.length > _most)
        Text(
          isAr ? 'فيه ${found.length - _most} كمان. اكتب في البحث عشان تلاقيهم.' : '${found.length - _most} more. Search to find them.',
          textAlign: TextAlign.center,
          style: muted,
        ),
    ]);
  }
}

/// One line of a table of totals: a machine, shift, operator or maintenance person with what was counted for
/// them. [onOpen] shows the stops behind it; a shift has two kinds, those it began and those it finished.
class StopTotalsCard extends StatelessWidget {
  final TotalsBy by;
  final StopTotals row;
  final List<TotalsColumn> columns;
  final void Function(ChoiceKey key, String value) onOpen;
  const StopTotalsCard({super.key, required this.by, required this.row, required this.columns, required this.onOpen});

  @override
  Widget build(BuildContext context) {
    final colors = CmmsColors.of(context);
    final isAr = context.isArabic;
    final shift = by == TotalsBy.shift;
    final muted = AppText.caption(context, color: colors.inkMuted);
    String text(TotalsColumn c) => switch (c.value(row)) {
          null => '—',
          final v => c.hours ? hoursText(v.toDouble(), isAr) : '$v',
        };
    return AppCard(
      onTap: shift ? null : () => onOpen(by.key, row.value),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Expanded(child: Text(row.label, style: AppText.heading(context))),
          if (!shift) Icon(Icons.chevron_right_rounded, size: AppIconSize.md, color: colors.inkMuted),
        ]),
        const SizedBox(height: AppSpace.xxs),
        for (final c in columns)
          Padding(
            padding: const EdgeInsets.only(top: AppSpace.xxs),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Expanded(child: Text(c.title, style: muted)),
              const SizedBox(width: AppSpace.sm),
              Text(text(c), style: AppText.label(context, color: c.value(row) == 0 ? colors.inkMuted : colors.ink)),
            ]),
          ),
        if (shift && (row.count > 0 || row.finished > 0))
          Wrap(spacing: AppSpace.xs, children: [
            if (row.count > 0)
              AppButton(
                key: Key('began_${row.value}'),
                label: isAr ? 'وريني اللي بدأ فيها' : 'Show what began on it',
                variant: AppButtonVariant.text,
                onPressed: () => onOpen(ChoiceKey.shift, row.value),
              ),
            if (row.finished > 0)
              AppButton(
                key: Key('finished_${row.value}'),
                label: isAr ? 'وريني اللي خلّصته' : 'Show what it finished',
                variant: AppButtonVariant.text,
                onPressed: () => onOpen(ChoiceKey.fixed, row.value),
              ),
          ]),
      ]),
    );
  }
}
