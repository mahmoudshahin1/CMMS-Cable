import 'package:flutter/material.dart';
import '../../../../core/auth/user_directory_helper.dart';
import '../../../../core/di/service_locator.dart';
import '../../../../core/config/app_config.dart';
import '../../../../core/errors/friendly_error.dart';
import '../../../../core/localization/app_strings.dart';
import '../../../../core/design/app_typography.dart';
import '../../../../core/design/cmms_colors.dart';
import '../../../../core/design/tokens.dart';
import '../../../../core/sync/outbox/outbox_local_data_source.dart';
import '../../../../core/sync/outbox/outbox_sync_engine.dart';
import '../../../auth/domain/enums/user_role.dart';
import '../../../auth/domain/models/user_model.dart';
import '../../data/datasources/work_order_outbox_factory.dart';
import '../../data/specialty_tracks_service.dart';
import '../../domain/logic/repair_rights.dart';
import '../../domain/models/specialty_track_item.dart';
import 'repair/technician_picker_sheet.dart';
import 'repair/track_completion_sheet.dart';

class SpecialtyTracksCard extends StatefulWidget {
  const SpecialtyTracksCard({
    super.key,
    required this.workOrderId,
    required this.currentUser,
    required this.revision,
    this.service,
    this.onTracksLoaded,
    this.onTrackUpdated,
  });

  final String workOrderId;
  final UserModel? currentUser;

  /// Changes whenever the order does, so the halves are read again.
  final Object revision;
  final SpecialtyTracksService? service;
  final ValueChanged<List<SpecialtyTrackItem>>? onTracksLoaded;
  final VoidCallback? onTrackUpdated;

  @override
  State<SpecialtyTracksCard> createState() => _SpecialtyTracksCardState();
}

class _SpecialtyTracksCardState extends State<SpecialtyTracksCard> {
  late final SpecialtyTracksService _service =
      widget.service ?? SpecialtyTracksService();
  List<SpecialtyTrackItem> _tracks = const [];
  bool _busy = false;

  /// What was written for a trade when its finish did not go through.
  final Map<String, TrackCompletion> _drafts = {};
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(SpecialtyTracksCard old) {
    super.didUpdateWidget(old);
    if (old.revision != widget.revision) _load();
  }

  Future<void> _load() async {
    try {
      final list = await _service.fetchTracks(widget.workOrderId);
      if (!mounted) return;
      setState(() {
        _tracks = list;
        _error = null;
      });
      widget.onTracksLoaded?.call(list);
    } catch (e) {
      // Without a connection the card keeps what it had.
      debugPrint('SpecialtyTracksCard: $e');
    }
  }

  String _statusLabel(String status, bool isAr) => switch (status) {
        'completed' => isAr ? 'خلص' : 'Done',
        'inProgress' => isAr ? 'شغالين عليه' : 'In work',
        'assigned' => isAr ? 'مع فني' : 'Assigned',
        _ => isAr ? 'لسه ما بدأش' : 'Not started',
      };

  bool _canManage(SpecialtyTrackItem track) {
    final user = widget.currentUser;
    if (user == null || track.status == 'completed') return false;
    if (!AppConfig.instance.can('order_assign', orElse: user.role.isMaintenanceLead || user.role == UserRole.plantManager)) {
      return false;
    }
    // A supervisor of one trade manages only that half.
    final spec = user.role == UserRole.maintenanceSupervisor ? (user.speciality ?? '').trim().toLowerCase() : '';
    return spec.isEmpty || spec == 'both' || spec == track.specialty;
  }

  bool get _mayRepair => switch (widget.currentUser) {
        null => false,
        final user => canExecuteRepairs(user),
      };

  bool _canExecute(SpecialtyTrackItem track) =>
      _canManage(track) ||
      (track.status != 'completed' &&
          _mayRepair &&
          track.assignedTo == widget.currentUser?.id);

  Future<void> _runAction(Future<void> Function() fn) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await fn();
      await _load();
      widget.onTrackUpdated?.call();
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = friendlyError(e, context.isArabic));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _complete(SpecialtyTrackItem track) async {
    final done = await showTrackCompletionSheet(
      context,
      track: track,
      draft: _drafts[track.specialty],
    );
    if (done == null || !mounted) return;
    _drafts[track.specialty] = done;
    await _runAction(() async {
      await _sendFiles(done);
      await _service.completeTrack(
        workOrderId: widget.workOrderId,
        specialty: track.specialty,
        rootCause: done.rootCause,
        actionsTaken: done.actionsTaken,
        failureCode: done.failureCode,
        durationMinutes: done.minutes,
        notes: done.notes,
      );
      _drafts.remove(track.specialty);
    });
  }

  /// Before the finish, because the admin may ask for a photo first.
  /// Without a connection they wait in the queue and go by themselves later.
  Future<void> _sendFiles(TrackCompletion done) async {
    final files = [
      for (final path in done.photoPaths) (path, 'photo'),
      if (done.voicePath != null) (done.voicePath!, 'voice'),
    ];
    if (files.isEmpty) return;
    final queue = getIt<OutboxLocalDataSource>();
    for (final (path, kind) in files) {
      await queue.enqueue(
        WorkOrderOutboxFactory.addAttachment(
          widget.workOrderId,
          localPath: path,
          kind: kind,
        ),
      );
    }
    await getIt<OutboxSyncEngine>().syncNow();
  }

  Future<void> _giveTo(SpecialtyTrackItem track) async {
    final technician = await showTechnicianPicker(context, track.specialty);
    if (technician == null || !mounted) return;
    await _runAction(
      () => _service.assign(widget.workOrderId, track.specialty, technician.id),
    );
  }

  @override
  Widget build(BuildContext context) {
    // One trade only: the order's own form is the whole repair.
    if (_tracks.length < 2) return const SizedBox.shrink();
    final isAr = context.isArabic;
    final colors = CmmsColors.of(context);

    return Container(
      margin: const EdgeInsets.only(bottom: AppSpace.sm + 4),
      padding: const EdgeInsets.all(AppSpace.md),
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: AppRadius.mdAll,
        border: Border.all(color: colors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            isAr
                ? 'شغل الميكانيكا والكهرباء'
                : 'Mechanical and electrical work',
            style: AppText.label(context).copyWith(fontWeight: FontWeight.w800),
          ),
          if (_error != null) ...[
            const SizedBox(height: 6),
            Text(
              _error!,
              style: AppText.caption(context).copyWith(color: colors.danger),
            ),
          ],
          const SizedBox(height: 8),
          for (final tr in _tracks)
            Container(
              margin: const EdgeInsets.only(top: 8),
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: colors.bg,
                borderRadius: AppRadius.smAll,
                border: Border.all(color: colors.border),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        tr.specialty == 'mechanical'
                            ? (isAr ? 'ميكانيكي' : 'Mechanical')
                            : (isAr ? 'كهربائي' : 'Electrical'),
                        style: AppText.label(context).copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      Text(
                        _statusLabel(tr.status, isAr),
                        style: AppText.caption(context).copyWith(
                          fontWeight: FontWeight.w700,
                          color: tr.status == 'completed'
                              ? colors.success
                              : colors.brand,
                        ),
                      ),
                    ],
                  ),
                  if (UserDirectoryHelper.resolveName(tr.assignedTo)
                      case final name?)
                    Text(name, style: AppText.caption(context)),
                  if (tr.durationMinutes != null)
                    Text(
                      isAr
                          ? 'المدة: ${tr.durationMinutes} دقيقة'
                          : 'Duration: ${tr.durationMinutes} min',
                      style: AppText.caption(context),
                    ),
                  if (tr.status != 'completed' && _canExecute(tr)) ...[
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 8,
                      children: [
                        if (_canManage(tr))
                          OutlinedButton(
                            key: Key('track_give_${tr.specialty}'),
                            onPressed: _busy ? null : () => _giveTo(tr),
                            child: Text(
                              tr.assignedTo == null
                                  ? (isAr ? 'اختار فني' : 'Choose technician')
                                  : (isAr ? 'غيّر الفني' : 'Change technician'),
                            ),
                          ),
                        if (_canManage(tr) &&
                            _mayRepair &&
                            tr.assignedTo != widget.currentUser?.id)
                          OutlinedButton(
                            onPressed: _busy
                                ? null
                                : () => _runAction(
                                    () => _service.assign(
                                      widget.workOrderId,
                                      tr.specialty,
                                      widget.currentUser!.id,
                                    ),
                                  ),
                            child: Text(isAr ? 'هستلمه أنا' : 'Assign to me'),
                          ),
                        if (!_mayRepair)
                          const SizedBox.shrink()
                        else if (tr.status != 'inProgress')
                          ElevatedButton(
                            onPressed: _busy
                                ? null
                                : () => _runAction(
                                    () => _service.startTrack(
                                      widget.workOrderId,
                                      tr.specialty,
                                    ),
                                  ),
                            child: Text(isAr ? 'بدء' : 'Start'),
                          )
                        else
                          ElevatedButton(
                            onPressed: _busy
                                ? null
                                : () => _complete(tr),
                            child: Text(isAr ? 'إتمام' : 'Complete'),
                          ),
                      ],
                    ),
                  ],
                ],
              ),
            ),
        ],
      ),
    );
  }
}
