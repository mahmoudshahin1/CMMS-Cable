import 'package:flutter/material.dart';
import '../../../../core/config/app_config.dart';
import '../../../../core/design/app_typography.dart';
import '../../../../core/design/cmms_colors.dart';
import '../../../../core/design/tokens.dart';
import '../../../auth/domain/enums/user_role.dart';
import '../../../auth/domain/models/user_model.dart';
import '../../data/specialty_tracks_service.dart';

class SpecialtyTracksCard extends StatefulWidget {
  const SpecialtyTracksCard({
    super.key,
    required this.workOrderId,
    required this.currentUser,
    this.service,
    this.onTrackUpdated,
  });

  final String workOrderId;
  final UserModel? currentUser;
  final SpecialtyTracksService? service;
  final VoidCallback? onTrackUpdated;

  @override
  State<SpecialtyTracksCard> createState() => _SpecialtyTracksCardState();
}

class _SpecialtyTracksCardState extends State<SpecialtyTracksCard> {
  late final SpecialtyTracksService _service =
      widget.service ?? SpecialtyTracksService();
  List<SpecialtyTrackItem> _tracks = const [];
  bool _loading = true;
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final list = await _service.fetchTracks(widget.workOrderId);
      if (!mounted) return;
      setState(() {
        _tracks = list;
        _loading = false;
        _error = null;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _loading = false);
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

  bool _canExecute(SpecialtyTrackItem track) {
    if (_canManage(track)) return true;
    final user = widget.currentUser;
    if (user == null || track.status == 'completed') return false;
    return AppConfig.instance.can('order_execute', orElse: user.role == UserRole.maintenanceTech) &&
        track.assignedTo == user.id;
  }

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
      setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _promptComplete(SpecialtyTrackItem track, bool isAr) async {
    final rootCtrl = TextEditingController(text: track.rootCause ?? '');
    final actionsCtrl = TextEditingController(text: track.actionsTaken ?? '');
    final durCtrl = TextEditingController(
      text: track.durationMinutes?.toString() ?? '',
    );
    final notesCtrl = TextEditingController(text: track.notes ?? '');

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(
          isAr
              ? 'إتمام مسار ${track.specialty == 'mechanical' ? 'الميكانيكا' : 'الكهرباء'}'
              : 'Complete ${track.specialty} track',
        ),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: rootCtrl,
                decoration: InputDecoration(
                  labelText: isAr ? 'السبب الجذري *' : 'Root cause *',
                ),
                maxLines: 2,
              ),
              const SizedBox(height: 8),
              TextField(
                controller: actionsCtrl,
                decoration: InputDecoration(
                  labelText: isAr ? 'الإجراءات المتخذة *' : 'Actions taken *',
                ),
                maxLines: 2,
              ),
              const SizedBox(height: 8),
              TextField(
                controller: durCtrl,
                keyboardType: TextInputType.number,
                decoration: InputDecoration(
                  labelText: isAr ? 'مدة التوقف (دقيقة)' : 'Duration (min)',
                ),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: notesCtrl,
                decoration: InputDecoration(
                  labelText: isAr ? 'ملاحظات' : 'Notes',
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(isAr ? 'إلغاء' : 'Cancel'),
          ),
          FilledButton(
            onPressed: () {
              if (rootCtrl.text.trim().isEmpty ||
                  actionsCtrl.text.trim().isEmpty) {
                return;
              }
              Navigator.pop(ctx, true);
            },
            child: Text(isAr ? 'إتمام' : 'Complete'),
          ),
        ],
      ),
    );

    if (ok == true) {
      final dur = int.tryParse(durCtrl.text.trim());
      await _runAction(
        () => _service.completeTrack(
          workOrderId: widget.workOrderId,
          specialty: track.specialty,
          rootCause: rootCtrl.text,
          actionsTaken: actionsCtrl.text,
          durationMinutes: dur,
          notes: notesCtrl.text,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_loading || _tracks.isEmpty) return const SizedBox.shrink();
    final isAr = Localizations.localeOf(context).languageCode == 'ar';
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
                        if (_canManage(tr) &&
                            tr.assignedTo != widget.currentUser?.id)
                          OutlinedButton(
                            onPressed: _busy
                                ? null
                                : () => _runAction(
                                    () => _service.assignToSelf(
                                      widget.workOrderId,
                                      tr.specialty,
                                      widget.currentUser!.id,
                                    ),
                                  ),
                            child: Text(isAr ? 'هستلمه أنا' : 'Assign to me'),
                          ),
                        if (tr.status != 'inProgress')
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
                                : () => _promptComplete(tr, isAr),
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
