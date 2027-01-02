import 'dart:async';
import '../../../../core/design/cmms_colors.dart';
import 'dart:io';
import 'dart:typed_data';
import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'package:just_audio/just_audio.dart';
import 'package:path_provider/path_provider.dart';
import 'package:record/record.dart';
import '../../../../core/storage/attachment_service.dart';
import '../../../../core/localization/app_strings.dart';
import '../../../../core/widgets/c_kit.dart';
import 'voice_note_player_view.dart';

/// Maximum length of a single voice note; recording auto-stops here.
const Duration maxVoiceNoteDuration = Duration(minutes: 3);

/// Records voice notes to an app-private file so they survive offline submission.
class VoiceNoteRecorderWidget extends StatefulWidget {
  final String label;
  final String? initialAudioUrl;
  final bool isEditable;
  final String? workOrderId;
  final ValueChanged<String?> onAudioUrlChanged;
  final Future<String?> Function(Uint8List bytes, String fileName)?
  onUploadAudio;
  final bool bare;

  /// Also offers a sound that is already on the phone.
  final bool allowFile;

  /// True while a recording runs or is being saved.
  final ValueChanged<bool>? onBusyChanged;

  /// Replaces the phone's file chooser in tests.
  final Future<String?> Function()? pickFileOverride;

  const VoiceNoteRecorderWidget({
    super.key,
    required this.label,
    this.initialAudioUrl,
    required this.isEditable,
    this.workOrderId,
    required this.onAudioUrlChanged,
    this.onUploadAudio,
    this.bare = false,
    this.allowFile = false,
    this.onBusyChanged,
    this.pickFileOverride,
  });

  @override
  State<VoiceNoteRecorderWidget> createState() =>
      _VoiceNoteRecorderWidgetState();
}

class _VoiceNoteRecorderWidgetState extends State<VoiceNoteRecorderWidget> {
  final AudioRecorder _recorder = AudioRecorder();
  final AudioPlayer _player = AudioPlayer();
  String? _audioUrl;
  bool _isRecording = false;
  bool _isUploading = false;

  /// Written in place: inside a sheet a message at the bottom of the page would be behind it.
  String? _problem;
  Duration _recordDuration = Duration.zero;
  Duration _position = Duration.zero;
  Duration _duration = Duration.zero;
  Timer? _recordTimer;
  StreamSubscription<Duration>? _positionSub;
  StreamSubscription<Duration?>? _durationSub;
  StreamSubscription<PlayerState>? _playerStateSub;

  @override
  void initState() {
    super.initState();
    _audioUrl = widget.initialAudioUrl;
    _positionSub = _player.positionStream.listen((value) {
      if (mounted) setState(() => _position = value);
    });
    _durationSub = _player.durationStream.listen((value) {
      if (mounted) setState(() => _duration = value ?? Duration.zero);
    });
    _playerStateSub = _player.playerStateStream.listen((state) {
      if (mounted && state.processingState == ProcessingState.completed) {
        setState(() => _position = Duration.zero);
      }
    });
  }

  @override
  void didUpdateWidget(covariant VoiceNoteRecorderWidget oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.initialAudioUrl != oldWidget.initialAudioUrl) {
      _audioUrl = widget.initialAudioUrl;
    }
  }

  @override
  void dispose() {
    final busy = widget.onBusyChanged;
    if ((_isRecording || _isUploading) && busy != null) {
      // The recording ends with this widget; the button that waits for it must not wait for ever.
      WidgetsBinding.instance.addPostFrameCallback((_) => busy(false));
    }
    _recordTimer?.cancel();
    _positionSub?.cancel();
    _durationSub?.cancel();
    _playerStateSub?.cancel();
    unawaited(_recorder.dispose());
    unawaited(_player.dispose());
    super.dispose();
  }

  Future<void> _startRecording() async {
    try {
      if (!await _recorder.hasPermission()) {
        _showMessage('اسمح للتطبيق يستخدم المايك عشان تسجل', 'Allow the microphone to record a voice note');
        return;
      }
      final directory = await getApplicationDocumentsDirectory();
      final filePath =
          '${directory.path}${Platform.pathSeparator}'
          'voice_note_${DateTime.now().microsecondsSinceEpoch}.m4a';
      await _recorder.start(
        const RecordConfig(encoder: AudioEncoder.aacLc, bitRate: 64000),
        path: filePath,
      );
      if (!mounted) return;
      setState(() {
        _isRecording = true;
        _problem = null;
        _recordDuration = Duration.zero;
      });
      widget.onBusyChanged?.call(true);
      _recordTimer?.cancel();
      _recordTimer = Timer.periodic(const Duration(seconds: 1), (_) {
        if (!mounted) return;
        setState(() => _recordDuration += const Duration(seconds: 1));
        // Cap length: 3 min of AAC @64 kbps is ~1.4 MB, far below the 10 MB
        // bucket limit, so an over-long note never fails at upload time.
        if (_isRecording && _recordDuration >= maxVoiceNoteDuration) {
          _stopRecording();
        }
      });
    } catch (error) {
      debugPrint('Voice note: recording did not start: $error');
      _showMessage('التسجيل مبدأش. جرّب تاني', 'Recording did not start. Try again');
    }
  }

  Future<void> _stopRecording() async {
    _recordTimer?.cancel();
    setState(() {
      _isRecording = false;
      _isUploading = true;
    });
    try {
      final recordedPath = await _recorder.stop();
      if (recordedPath == null) {
        throw StateError('The recorder did not produce an audio file.');
      }
      final recordedFile = File(recordedPath);
      if (!await recordedFile.exists() || await recordedFile.length() == 0) {
        throw StateError('The recorded audio file is empty.');
      }

      // Tests and integrations may inject an uploader. Normal reporting keeps the
      // file local; the outbox uploads it after the work order has been created.
      final resolvedPath = widget.onUploadAudio == null
          ? recordedPath
          : await widget.onUploadAudio!(
              await recordedFile.readAsBytes(),
              'voice_note_${DateTime.now().millisecondsSinceEpoch}.m4a',
            );
      if (resolvedPath == null) {
        throw StateError('Voice note upload returned no storage path.');
      }
      if (!mounted) return;
      setState(() {
        _audioUrl = resolvedPath;
        _isRecording = false;
      });
      widget.onAudioUrlChanged(resolvedPath);
    } catch (error) {
      if (mounted) {
        setState(() => _isRecording = false);
        debugPrint('Voice note: not saved: $error');
        _showMessage('التسجيل متحفظش. جرّب تاني', 'The voice note was not saved. Try again');
      }
    } finally {
      if (mounted) {
        setState(() => _isUploading = false);
        widget.onBusyChanged?.call(false);
      }
    }
  }

  Future<String?> _askForFile() async {
    final picked = await openFile(
      acceptedTypeGroups: const [
        XTypeGroup(label: 'audio', mimeTypes: ['audio/*'], extensions: ['m4a', 'mp3', 'aac', 'wav', 'ogg', 'opus']),
      ],
    );
    return picked?.path;
  }

  /// The chosen sound is copied into the app: the phone may clear the chooser's copy before it is sent.
  Future<void> _chooseFile() async {
    setState(() {
      _isUploading = true;
      _problem = null;
    });
    try {
      final path = await (widget.pickFileOverride ?? _askForFile)();
      if (path == null) return;
      final file = File(path);
      final name = file.uri.pathSegments.last;
      AttachmentService().validateVoiceNote(sizeBytes: await file.length(), fileName: name);
      final directory = await getApplicationDocumentsDirectory();
      final copy = await file.copy(
        '${directory.path}${Platform.pathSeparator}'
        'voice_note_${DateTime.now().microsecondsSinceEpoch}${name.substring(name.lastIndexOf('.')).toLowerCase()}',
      );
      if (!mounted) return;
      setState(() => _audioUrl = copy.path);
      widget.onAudioUrlChanged(copy.path);
    } on AttachmentValidationException catch (error) {
      debugPrint('Voice note: file refused: $error');
      _showMessage('الملف ده مينفعش. اختار ملف صوت أقل من 10 ميجا', 'This file cannot be used. Choose a sound under 10 MB');
    } catch (error) {
      debugPrint('Voice note: file not read: $error');
      _showMessage('الملف متفتحش. جرّب ملف تاني', 'The file could not be opened. Try another one');
    } finally {
      if (mounted) setState(() => _isUploading = false);
    }
  }

  Future<void> _togglePlayback() async {
    try {
      if (_player.playing) {
        await _player.pause();
        return;
      }
      final audio = _audioUrl;
      if (audio == null) return;
      if (audio.startsWith('http://') || audio.startsWith('https://')) {
        await _player.setUrl(audio);
      } else if (await File(audio).exists()) {
        await _player.setFilePath(audio);
      } else {
        final file = await AttachmentService().downloadToCache(audio);
        await _player.setFilePath(file.path);
      }
      await _player.play();
    } catch (error) {
      debugPrint('Voice note: not played: $error');
      _showMessage('التسجيل مش شغال دلوقتي. جرّب تاني', 'The voice note could not be played. Try again');
    }
  }

  Future<void> _deleteAudio() async {
    await _player.stop();
    final audio = _audioUrl;
    if (audio != null && await File(audio).exists()) {
      await File(audio).delete();
    }
    if (!mounted) return;
    setState(() {
      _audioUrl = null;
      _position = Duration.zero;
      _duration = Duration.zero;
    });
    widget.onAudioUrlChanged(null);
  }

  void _showMessage(String ar, String en) {
    if (!mounted) return;
    if (widget.allowFile) {
      setState(() => _problem = context.isArabic ? ar : en);
      return;
    }
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(context.isArabic ? ar : en)));
  }

  @override
  Widget build(BuildContext context) {
    final content = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            CIconTile(
              icon: Icons.mic_none_rounded,
              color: CmmsColors.of(context).brand,
              size: 30,
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                widget.label.toUpperCase(),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: cMutedColor(context),
                  fontSize: 11,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 0.6,
                ),
              ),
            ),
            if (_isUploading)
              const SizedBox(
                width: 14,
                height: 14,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
          ],
        ),
        const SizedBox(height: 10),
        if (_audioUrl != null)
          VoiceNotePlayerView(
            player: _player,
            position: _position,
            duration: _duration,
            isEditable: widget.isEditable && !_isUploading,
            onTogglePlayback: _togglePlayback,
            onDeleteAudio: _deleteAudio,
          )
        else if (_isRecording)
          VoiceNoteRecordingView(
            recordSeconds: _recordDuration.inSeconds,
            onStopRecording: _stopRecording,
          )
        else
          _buildIdleRecordPrompt(context),
        if (widget.allowFile && widget.isEditable && _audioUrl == null && !_isRecording)
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: TextButton.icon(
              key: const Key('voice_note_choose_file'),
              onPressed: _isUploading ? null : _chooseFile,
              icon: const Icon(Icons.audio_file_outlined, size: 18),
              label: Text(context.isArabic ? 'أو اختار ملف صوت من الموبايل' : 'Or choose a sound file'),
            ),
          ),
        if (_problem != null)
          Text(
            _problem!,
            style: TextStyle(color: CmmsColors.of(context).danger, fontSize: 12.5),
          ),
      ],
    );

    if (widget.bare) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: content,
      );
    }

    return CCard(
      radius: 14,
      padding: const EdgeInsets.all(14),
      child: content,
    );
  }

  Widget _buildIdleRecordPrompt(BuildContext context) {
    if (!widget.isEditable) {
      return Text(
        context.isArabic ? 'مفيش تسجيل صوت' : 'No voice note',
        style: TextStyle(
          color: cMutedColor(context),
          fontSize: 12,
          fontStyle: FontStyle.italic,
        ),
      );
    }
    return Material(
      color: cFieldColor(context),
      borderRadius: BorderRadius.circular(30),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: _isUploading ? null : _startRecording,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 12),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                Icons.mic,
                color: (Theme.of(context).brightness == Brightness.dark) ? CmmsColors.of(context).brand : CmmsColors.of(context).brand,
                size: 18,
              ),
              const SizedBox(width: 8),
              Flexible(
                child: Text(
                  context.tr('cwo_voice_record'),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: (Theme.of(context).brightness == Brightness.dark) ? CmmsColors.of(context).brand : CmmsColors.of(context).brand,
                    fontSize: 13,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
