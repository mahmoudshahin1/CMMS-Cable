import 'package:flutter/material.dart';

import '../../core/design/app_typography.dart';
import '../../core/design/cmms_colors.dart';
import '../../core/design/components/components.dart';
import '../../core/design/tokens.dart';
import '../../core/errors/friendly_error.dart';
import '../../core/localization/app_strings.dart';
import '../notifications/notification_center.dart' show shortTime;
import 'flow_repository.dart';

/// One question: the answer buttons for whoever is asked, what came out of it for the others.
class FlowQuestionTile extends StatefulWidget {
  final FlowQuestion question;
  final FlowRepository repository;
  final VoidCallback onAnswered;

  /// The server said no, or its reply was lost: time to read again.
  /// Not taken, and why: somebody else may have been faster.
  final ValueChanged<String>? onStale;
  const FlowQuestionTile({super.key, required this.question, required this.onAnswered, this.onStale, this.repository = const FlowRepository()});

  @override
  State<FlowQuestionTile> createState() => _FlowQuestionTileState();
}

class _FlowQuestionTileState extends State<FlowQuestionTile> {
  bool _busy = false;
  String? _error;

  Future<void> _answer(String answer) async {
    final isAr = context.isArabic;
    final note = await showAppSheet<String>(
      context,
      title: widget.question.title(isAr),
      body: (sheet) => _NoteForm(
        refusing: answer == 'no',
        task: answer == 'done',
        // A refusal always says why.
        required: answer == 'no' || widget.question.noteRequired,
      ),
    );
    if (note == null || !mounted) return;
    setState(() => (_busy = true, _error = null));
    try {
      await widget.repository.answer(widget.question.id, answer, note);
      widget.onAnswered();
    } catch (e) {
      final why = friendlyError(e, isAr);
      if (mounted) setState(() => _error = why);
      widget.onStale?.call(why);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = CmmsColors.of(context);
    final isAr = context.isArabic;
    final q = widget.question;
    final text = q.text(isAr);
    final state = q.waiting
        ? [
            q.late ? (isAr ? 'عدّت المهلة' : 'Past its time') : (isAr ? 'مستني الرد' : 'Waiting for an answer'),
            if (q.dueAt != null) '${isAr ? 'المهلة' : 'due'} ${shortTime(q.dueAt!)}',
            if (q.agreed.isNotEmpty) '${isAr ? 'وافق لحد دلوقتي' : 'agreed so far'}: ${q.agreed.join(isAr ? '، ' : ', ')}',
          ].join(' · ')
        : [
            q.refused ? (isAr ? 'رفض' : 'Refused') : q.isTask ? (isAr ? 'تم' : 'Done') : (isAr ? 'وافق' : 'Approved'),
            q.by ?? (isAr ? 'لوحدها بعد المهلة' : 'by itself when the time ran out'),
            if (q.answeredAt != null) shortTime(q.answeredAt!),
            if (q.note.isNotEmpty) q.note,
          ].join(' · ');
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Icon(
          q.waiting ? Icons.hourglass_top_rounded : q.refused ? Icons.cancel_rounded : Icons.check_circle_rounded,
          size: AppIconSize.md,
          color: q.waiting ? colors.warning : q.refused ? colors.danger : colors.success,
        ),
        const SizedBox(width: AppSpace.xs),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(q.title(isAr), style: AppText.label(context)),
            if (text.isNotEmpty) Text(text, style: AppText.body(context)),
            Text(state, style: AppText.caption(context, color: q.late ? colors.danger : colors.inkMuted)),
          ]),
        ),
      ]),
      if (q.mine)
        Padding(
          padding: const EdgeInsets.only(top: AppSpace.xs),
          child: Row(children: [
            if (q.takes('no')) ...[
              Expanded(
                child: AppButton.outline(
                  key: Key('flow_no_${q.id}'),
                  label: isAr ? 'ارفض' : 'Refuse',
                  onPressed: _busy ? null : () => _answer('no'),
                ),
              ),
              const SizedBox(width: AppSpace.xs),
            ],
            if (q.takes('yes') || q.takes('done'))
              Expanded(
                child: AppButton.primary(
                  key: Key('flow_yes_${q.id}'),
                  label: q.takes('done') ? (isAr ? 'تم' : 'Done') : (isAr ? 'موافق' : 'Approve'),
                  loading: _busy,
                  onPressed: _busy ? null : () => _answer(q.takes('done') ? 'done' : 'yes'),
                ),
              ),
          ]),
        ),
      if (_error != null)
        Padding(
          padding: const EdgeInsets.only(top: AppSpace.xs),
          child: Text(_error!, style: AppText.caption(context, color: colors.danger)),
        ),
    ]);
  }
}

/// The note that goes with an answer; gives it back when the button is pressed.
class _NoteForm extends StatefulWidget {
  final bool refusing;
  final bool task;
  final bool required;
  const _NoteForm({required this.refusing, required this.task, required this.required});

  @override
  State<_NoteForm> createState() => _NoteFormState();
}

class _NoteFormState extends State<_NoteForm> {
  final _note = TextEditingController();
  bool _missing = false;

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  void _send() {
    final text = _note.text.trim();
    if (widget.required && text.isEmpty) {
      setState(() => _missing = true);
      return;
    }
    Navigator.of(context).pop(text);
  }

  @override
  Widget build(BuildContext context) {
    final isAr = context.isArabic;
    final hint = widget.refusing
        ? (isAr ? 'ليه؟ (مطلوب)' : 'Why? (required)')
        : widget.required
            ? (isAr ? 'ملاحظة (مطلوبة)' : 'Note (required)')
            : (isAr ? 'ملاحظة' : 'Note');
    return Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      TextField(
        key: const Key('flow_note'),
        controller: _note,
        autofocus: widget.required,
        maxLength: 1000,
        minLines: 1,
        maxLines: 4,
        decoration: InputDecoration(
          counterText: '',
          hintText: hint,
          errorText: _missing ? (isAr ? 'اكتب ملاحظة الأول' : 'Write a note first') : null,
        ),
      ),
      const SizedBox(height: AppSpace.sm),
      if (widget.refusing)
        AppButton.danger(key: const Key('flow_send'), label: isAr ? 'أكّد الرفض' : 'Confirm the refusal', expanded: true, onPressed: _send)
      else
        AppButton.primary(
          key: const Key('flow_send'),
          label: widget.task ? (isAr ? 'تم' : 'Done') : (isAr ? 'موافق' : 'Approve'),
          expanded: true,
          onPressed: _send,
        ),
    ]);
  }
}
