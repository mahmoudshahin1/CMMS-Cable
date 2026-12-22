import 'package:flutter/material.dart';
import 'package:intl/intl.dart' show DateFormat;

import '../../../../core/design/app_typography.dart';
import '../../../../core/design/cmms_colors.dart';
import '../../../../core/design/components/components.dart';
import '../../../../core/design/tokens.dart';
import '../../../../core/errors/friendly_error.dart';
import '../../../../core/localization/app_strings.dart';
import '../../data/preventive_repository.dart';
import '../../domain/preventive_models.dart';

/// One date up close: make its order now, or move it with a reason.
/// Answers true when something changed.
Future<bool> showPmLineSheet(BuildContext context, {required PmBoard board, required PmLine line, required PreventiveRepository repository}) async =>
    await showAppSheet<bool>(
      context,
      title: '${line.code} · ${board.plans[line.planId]?.name(context.isArabic) ?? ''}',
      body: (_) => _PmLineActions(board: board, line: line, repository: repository),
    ) ??
    false;

class _PmLineActions extends StatefulWidget {
  final PmBoard board;
  final PmLine line;
  final PreventiveRepository repository;
  const _PmLineActions({required this.board, required this.line, required this.repository});

  @override
  State<_PmLineActions> createState() => _PmLineActionsState();
}

class _PmLineActionsState extends State<_PmLineActions> {
  final _reason = TextEditingController();
  DateTime? _day;
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _reason.dispose();
    super.dispose();
  }

  Future<void> _run(Future<void> Function() work) async {
    setState(() => (_busy = true, _error = null));
    try {
      await work();
      if (mounted) Navigator.of(context).pop(true);
    } catch (e) {
      if (mounted) setState(() => (_busy = false, _error = friendlyError(e, context.isArabic)));
    }
  }

  Future<void> _pick() async {
    final today = DateTime.now();
    final due = widget.line.due;
    final picked = await showDatePicker(
      context: context,
      initialDate: due.isBefore(widget.board.today) ? today : DateTime(due.year, due.month, due.day),
      firstDate: DateTime(today.year, today.month, today.day),
      lastDate: DateTime(today.year + 2),
    );
    if (picked != null && mounted) setState(() => _day = DateTime.utc(picked.year, picked.month, picked.day));
  }

  @override
  Widget build(BuildContext context) {
    final isAr = context.isArabic;
    final colors = CmmsColors.of(context);
    String text(DateTime d) => DateFormat.yMMMEd(isAr ? 'ar' : 'en').format(d);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
      Text('${isAr ? 'الميعاد' : 'Due'}: ${text(widget.line.due)}', style: AppText.body(context)),
      if (widget.line.doneAt != null)
        Text('${isAr ? 'آخر مرة' : 'Last done'}: ${text(widget.line.doneAt!)}', style: AppText.body(context, color: colors.inkMuted)),
      const SizedBox(height: AppSpace.md),
      if (_day == null) ...[
        if (widget.line.orderId == null)
          AppButton.primary(
            key: const Key('pm_now'),
            label: isAr ? 'اعمل الأمر دلوقتي' : 'Make the order now',
            icon: Icons.play_arrow_rounded,
            expanded: true,
            loading: _busy,
            onPressed: _busy ? null : () => _run(() => widget.repository.orderNow(widget.line)),
          ),
        const SizedBox(height: AppSpace.xs),
        AppButton.outline(label: isAr ? 'غيّر الميعاد' : 'Move the date', icon: Icons.event_rounded, expanded: true, onPressed: _busy ? null : _pick),
      ] else ...[
        AppButton.outline(label: text(_day!), icon: Icons.event_rounded, expanded: true, onPressed: _busy ? null : _pick),
        const SizedBox(height: AppSpace.sm),
        TextField(
          key: const Key('pm_reason'),
          controller: _reason,
          maxLength: 300,
          onChanged: (_) => setState(() {}),
          decoration: InputDecoration(labelText: isAr ? 'السبب' : 'Reason', counterText: ''),
        ),
        const SizedBox(height: AppSpace.sm),
        AppButton.primary(
          key: const Key('pm_move_save'),
          label: isAr ? 'حفظ الميعاد' : 'Save the date',
          expanded: true,
          loading: _busy,
          onPressed: _busy || _reason.text.trim().isEmpty ? null : () => _run(() => widget.repository.move(widget.line, _day!, _reason.text)),
        ),
      ],
      if (_error != null)
        Padding(padding: const EdgeInsets.only(top: AppSpace.sm), child: Text(_error!, style: AppText.label(context, color: colors.danger))),
    ]);
  }
}
