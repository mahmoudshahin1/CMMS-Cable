import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart' show ImageSource;

import '../../../../../core/config/app_config.dart';
import '../../../../../core/design/components/components.dart';
import '../../../../../core/design/tokens.dart';
import '../../../../../core/localization/app_strings.dart';
import '../../../../../core/utils/digits.dart';
import '../../../domain/models/specialty_track_item.dart';
import '../photos/photo_picker_row.dart';
import '../voice_note_recorder_widget.dart';
import 'failure_code_dropdown.dart';

typedef TrackCompletion = ({
  String rootCause,
  String actionsTaken,
  String? failureCode,
  int? minutes,
  String notes,
  List<String> photoPaths,
  String? voicePath,
});

/// What a technician writes to finish their half of a repair with two trades.
/// The cause is enough; photos, a sound and the rest are there for who needs them.
///
/// [draft] is what was written before a try that did not go through.
Future<TrackCompletion?> showTrackCompletionSheet(
  BuildContext context, {
  required SpecialtyTrackItem track,
  TrackCompletion? draft,
}) {
  return showModalBottomSheet<TrackCompletion>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Colors.transparent,
    builder: (_) => TrackCompletionSheet(track: track, draft: draft),
  );
}

class TrackCompletionSheet extends StatefulWidget {
  final SpecialtyTrackItem track;
  final TrackCompletion? draft;

  /// Replace the phone's own choosers in tests.
  final Future<String?> Function(ImageSource source)? pickImageOverride;
  final Future<String?> Function()? pickSoundOverride;

  const TrackCompletionSheet({
    super.key,
    required this.track,
    this.draft,
    this.pickImageOverride,
    this.pickSoundOverride,
  });

  @override
  State<TrackCompletionSheet> createState() => _TrackCompletionSheetState();
}

class _TrackCompletionSheetState extends State<TrackCompletionSheet> {
  late final _root = TextEditingController(
    text: widget.draft?.rootCause ?? widget.track.rootCause,
  );
  late final _actions = TextEditingController(
    text: widget.draft?.actionsTaken ?? widget.track.actionsTaken,
  );
  late final _minutes = TextEditingController(
    text: (widget.draft?.minutes ?? widget.track.durationMinutes)?.toString(),
  );
  late final _notes = TextEditingController(
    text: widget.draft?.notes ?? widget.track.notes,
  );
  late String? _failureCode =
      widget.draft?.failureCode ?? widget.track.failureCode;
  final List<PendingPhotoItem> _photos = [];
  String? _voicePath;
  bool _recording = false;
  bool _showMissing = false;

  bool get _causeMissing =>
      AppConfig.instance.requireRootCause && _root.text.trim().isEmpty;
  bool get _codeMissing =>
      AppConfig.instance.requireFailureCode && _failureCode == null;

  @override
  void dispose() {
    for (final c in [_root, _actions, _minutes, _notes]) {
      c.dispose();
    }
    super.dispose();
  }

  void _submit() {
    if (_causeMissing || _codeMissing) {
      setState(() => _showMissing = true);
      return;
    }
    Navigator.of(context).pop((
      rootCause: _root.text,
      actionsTaken: _actions.text,
      failureCode: _failureCode,
      minutes: int.tryParse(normalizeDigits(_minutes.text)),
      notes: _notes.text,
      photoPaths: [for (final p in _photos) p.localPath!],
      voicePath: _voicePath,
    ));
  }

  Widget _failureCodeField(BuildContext context) => FailureCodeDropdown(
        selectedCode: _failureCode,
        enabled: true,
        firstCategories: [widget.track.specialty],
        onSelected: (fc) => setState(() => _failureCode = fc.code),
      );

  @override
  Widget build(BuildContext context) {
    final isAr = context.isArabic;
    final codeRequired = AppConfig.instance.requireFailureCode;
    const gap = SizedBox(height: AppSpace.sm + 4);
    return AppSheet(
      title: widget.track.specialty == 'mechanical'
          ? (isAr ? 'شغل الميكانيكا خلص' : 'Mechanical work done')
          : (isAr ? 'شغل الكهرباء خلص' : 'Electrical work done'),
      body: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Room for the field's name, which rises over its edge.
          const SizedBox(height: AppSpace.sm),
          TextField(
            key: const Key('track_root_cause'),
            controller: _root,
            minLines: 2,
            maxLines: 4,
            onChanged: (_) {
              if (_showMissing) setState(() {});
            },
            decoration: InputDecoration(
              labelText: isAr ? 'سبب العطل' : 'Cause of the fault',
              hintText: isAr ? 'العطل كان من إيه؟' : 'What caused it?',
              errorText: _showMissing && _causeMissing
                  ? (isAr ? 'لازم تكتبها' : 'Required')
                  : null,
            ),
          ),
          if (codeRequired) ...[
            gap,
            _failureCodeField(context),
            if (_showMissing && _codeMissing)
              Text(
                context.tr('repair_missing_failure_code'),
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
          ],
          gap,
          PhotoPickerRow(
            title: isAr ? 'صور (اختياري)' : 'Photos (optional)',
            photos: _photos,
            pickImageOverride: widget.pickImageOverride,
            onPhotoAdded: (path) => setState(
              () => _photos.add(PendingPhotoItem(id: path, localPath: path)),
            ),
            onRemove: (i) => setState(() => _photos.removeAt(i)),
          ),
          gap,
          VoiceNoteRecorderWidget(
            label: isAr ? 'تسجيل صوت (اختياري)' : 'Voice note (optional)',
            isEditable: true,
            bare: true,
            allowFile: true,
            pickFileOverride: widget.pickSoundOverride,
            onBusyChanged: (busy) {
              if (mounted) setState(() => _recording = busy);
            },
            onAudioUrlChanged: (path) => setState(() => _voicePath = path),
          ),
          Theme(
            data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
            child: ExpansionTile(
              key: const Key('track_more_details'),
              tilePadding: EdgeInsets.zero,
              childrenPadding: const EdgeInsets.only(top: AppSpace.xs),
              maintainState: true,
              title: Text(isAr ? 'تفاصيل زيادة (اختياري)' : 'More details (optional)'),
              children: [
                TextField(
                  key: const Key('track_actions'),
                  controller: _actions,
                  minLines: 1,
                  maxLines: 3,
                  decoration: InputDecoration(
                    labelText: context.tr('cwo_actions_taken'),
                  ),
                ),
                if (!codeRequired) ...[gap, _failureCodeField(context)],
                gap,
                TextField(
                  controller: _minutes,
                  keyboardType: TextInputType.number,
                  decoration: InputDecoration(
                    labelText: isAr ? 'الشغل خد كام دقيقة؟' : 'Minutes of work',
                  ),
                ),
                gap,
                TextField(
                  controller: _notes,
                  decoration: InputDecoration(
                    labelText: isAr ? 'ملاحظات' : 'Notes',
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
      actions: [
        AppButton.primary(
          key: const Key('track_complete_confirm'),
          label: _recording
              ? (isAr ? 'وقّف التسجيل الأول' : 'Stop the recording first')
              : (isAr ? 'خلصت' : 'Done'),
          icon: Icons.check_rounded,
          expanded: true,
          onPressed: _recording ? null : _submit,
        ),
      ],
    );
  }
}
