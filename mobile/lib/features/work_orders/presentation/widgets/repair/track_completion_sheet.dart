import 'package:flutter/material.dart';

import '../../../../../core/config/app_config.dart';
import '../../../../../core/design/components/components.dart';
import '../../../../../core/design/tokens.dart';
import '../../../../../core/localization/app_strings.dart';
import '../../../../../core/utils/digits.dart';
import '../../../domain/models/specialty_track_item.dart';
import 'failure_code_dropdown.dart';

typedef TrackCompletion = ({
  String rootCause,
  String actionsTaken,
  String? failureCode,
  int? minutes,
  String notes,
});

/// What a technician writes to finish their half of a repair with two trades.
Future<TrackCompletion?> showTrackCompletionSheet(
  BuildContext context, {
  required SpecialtyTrackItem track,
}) {
  return showModalBottomSheet<TrackCompletion>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Colors.transparent,
    builder: (_) => _TrackCompletionSheet(track: track),
  );
}

class _TrackCompletionSheet extends StatefulWidget {
  final SpecialtyTrackItem track;
  const _TrackCompletionSheet({required this.track});

  @override
  State<_TrackCompletionSheet> createState() => _TrackCompletionSheetState();
}

class _TrackCompletionSheetState extends State<_TrackCompletionSheet> {
  late final _root = TextEditingController(text: widget.track.rootCause);
  late final _actions = TextEditingController(text: widget.track.actionsTaken);
  late final _minutes = TextEditingController(
    text: widget.track.durationMinutes?.toString(),
  );
  late final _notes = TextEditingController(text: widget.track.notes);
  late String? _failureCode = widget.track.failureCode;
  bool _showMissing = false;

  @override
  void dispose() {
    for (final c in [_root, _actions, _minutes, _notes]) {
      c.dispose();
    }
    super.dispose();
  }

  void _submit() {
    if (_root.text.trim().isEmpty ||
        _actions.text.trim().isEmpty ||
        (_failureCode == null && AppConfig.instance.requireFailureCode)) {
      setState(() => _showMissing = true);
      return;
    }
    Navigator.of(context).pop((
      rootCause: _root.text,
      actionsTaken: _actions.text,
      failureCode: _failureCode,
      minutes: int.tryParse(normalizeDigits(_minutes.text)),
      notes: _notes.text,
    ));
  }

  @override
  Widget build(BuildContext context) {
    final isAr = context.isArabic;
    String? missing(TextEditingController c) =>
        _showMissing && c.text.trim().isEmpty
            ? (isAr ? 'لازم تكتبها' : 'Required')
            : null;
    return AppSheet(
      title: widget.track.specialty == 'mechanical'
          ? (isAr ? 'شغل الميكانيكا خلص' : 'Mechanical work done')
          : (isAr ? 'شغل الكهرباء خلص' : 'Electrical work done'),
      body: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          FailureCodeDropdown(
            selectedCode: _failureCode,
            enabled: true,
            firstCategories: [widget.track.specialty],
            onSelected: (fc) => setState(() => _failureCode = fc.code),
          ),
          if (_showMissing &&
              _failureCode == null &&
              AppConfig.instance.requireFailureCode)
            Text(
              context.tr('repair_missing_failure_code'),
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          const SizedBox(height: AppSpace.sm),
          TextField(
            key: const Key('track_root_cause'),
            controller: _root,
            minLines: 1,
            maxLines: 3,
            decoration: InputDecoration(
              labelText: context.tr('cwo_root_cause'),
              errorText: missing(_root),
            ),
          ),
          const SizedBox(height: AppSpace.sm),
          TextField(
            key: const Key('track_actions'),
            controller: _actions,
            minLines: 1,
            maxLines: 3,
            decoration: InputDecoration(
              labelText: context.tr('cwo_actions_taken'),
              errorText: missing(_actions),
            ),
          ),
          const SizedBox(height: AppSpace.sm),
          TextField(
            controller: _minutes,
            keyboardType: TextInputType.number,
            decoration: InputDecoration(
              labelText: isAr
                  ? 'الشغل خد كام دقيقة؟ (اختياري)'
                  : 'Minutes of work (optional)',
            ),
          ),
          const SizedBox(height: AppSpace.sm),
          TextField(
            controller: _notes,
            decoration: InputDecoration(
              labelText: isAr ? 'ملاحظات (اختياري)' : 'Notes (optional)',
            ),
          ),
        ],
      ),
      actions: [
        AppButton.primary(
          key: const Key('track_complete_confirm'),
          label: isAr ? 'خلصت' : 'Done',
          icon: Icons.check_rounded,
          expanded: true,
          onPressed: _submit,
        ),
      ],
    );
  }
}
