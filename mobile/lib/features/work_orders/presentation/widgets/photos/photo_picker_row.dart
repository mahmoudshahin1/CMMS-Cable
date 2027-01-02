import 'dart:io';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:uuid/uuid.dart';

import '../../../../../core/di/service_locator.dart';
import '../../../../../core/design/app_typography.dart';
import '../../../../../core/design/cmms_colors.dart';
import '../../../../../core/design/components/components.dart';
import '../../../../../core/design/tokens.dart';
import '../../../../../core/localization/app_strings.dart';
import '../../../../../core/storage/attachment_service.dart';
import '../../../../../core/sync/outbox/outbox_local_data_source.dart';
import '../../../../../core/sync/outbox/outbox_sync_engine.dart';
import '../../../data/datasources/work_order_outbox_factory.dart';
import '../voice_note_recorder_widget.dart';

enum PhotoUploadState { idle, uploading, uploaded, failed }

class PendingPhotoItem {
  final String id;
  final String? localPath;
  final String? remoteUrl;
  final String? storagePath;
  final PhotoUploadState state;
  final double progress;

  /// `before` or `after` the repair; null on a photo that is not on the server yet.
  final String? phase;

  const PendingPhotoItem({
    required this.id,
    this.localPath,
    this.remoteUrl,
    this.storagePath,
    this.state = PhotoUploadState.idle,
    this.progress = 0,
    this.phase,
  });

  PendingPhotoItem copyWith({
    String? localPath,
    String? remoteUrl,
    String? storagePath,
    PhotoUploadState? state,
    double? progress,
  }) {
    return PendingPhotoItem(
      id: id,
      localPath: localPath ?? this.localPath,
      remoteUrl: remoteUrl ?? this.remoteUrl,
      storagePath: storagePath ?? this.storagePath,
      state: state ?? this.state,
      progress: progress ?? this.progress,
      phase: phase,
    );
  }
}

/// Reusable horizontal row of up to [maxPhotos] (5) photo thumbnails with
/// camera/gallery picker (`imageQuality: 70`, `maxWidth: 1600`), per-photo
/// upload progress overlay, retry icon on failed upload, and remove button.
class PhotoPickerRow extends StatelessWidget {
  static const int maxPhotos = 5;

  final List<PendingPhotoItem> photos;
  final ValueChanged<String> onPhotoAdded;
  final ValueChanged<int>? onRemove;
  final ValueChanged<int>? onRetry;
  final ValueChanged<PendingPhotoItem>? onTapPhoto;
  final bool editable;

  /// Replaces "photos of the fault or repair".
  final String? title;
  final Future<String?> Function(ImageSource source)? pickImageOverride;

  const PhotoPickerRow({
    super.key,
    required this.photos,
    required this.onPhotoAdded,
    this.onRemove,
    this.onRetry,
    this.onTapPhoto,
    this.editable = true,
    this.title,
    this.pickImageOverride,
  });

  Future<void> _pick(BuildContext context, ImageSource source) async {
    if (photos.length >= maxPhotos) return;
    String? pickedPath;
    if (pickImageOverride != null) {
      pickedPath = await pickImageOverride!(source);
    } else {
      final picker = ImagePicker();
      final xfile = await picker.pickImage(
        source: source,
        imageQuality: 70,
        maxWidth: 1600,
      );
      pickedPath = xfile?.path;
    }
    if (pickedPath != null && pickedPath.isNotEmpty) {
      onPhotoAdded(pickedPath);
    }
  }

  void _showSourcePicker(BuildContext context) {
    if (pickImageOverride != null) {
      _pick(context, ImageSource.gallery);
      return;
    }
    showAppSheet<void>(
      context,
      title: context.tr('wo_photos_add'),
      body: (ctx) {
        final colors = CmmsColors.of(ctx);
        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: colors.brand.withValues(alpha: 0.14),
                  borderRadius: AppRadius.smAll,
                ),
                child: Icon(
                  Icons.camera_alt_rounded,
                  color: colors.brand,
                  size: 20,
                ),
              ),
              title: Text(
                ctx.tr('wo_photos_camera'),
                style: AppText.label(ctx).copyWith(color: colors.ink, fontSize: 14),
              ),
              onTap: () {
                Navigator.of(ctx).pop();
                _pick(context, ImageSource.camera);
              },
            ),
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: colors.info.withValues(alpha: 0.14),
                  borderRadius: AppRadius.smAll,
                ),
                child: Icon(
                  Icons.photo_library_rounded,
                  color: colors.info,
                  size: 20,
                ),
              ),
              title: Text(
                ctx.tr('wo_photos_gallery'),
                style: AppText.label(ctx).copyWith(color: colors.ink, fontSize: 14),
              ),
              onTap: () {
                Navigator.of(ctx).pop();
                _pick(context, ImageSource.gallery);
              },
            ),
          ],
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = CmmsColors.of(context);
    final canAddMore = editable && photos.length < maxPhotos;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Icon(
              Icons.photo_camera_outlined,
              size: 16,
              color: colors.inkMuted,
            ),
            const SizedBox(width: 6),
            Expanded(
              child: Text(
                title ?? context.tr('wo_photos_title'),
                style: AppText.label(context).copyWith(color: colors.ink),
              ),
            ),
            Text(
              '${photos.length}/$maxPhotos',
              textDirection: TextDirection.ltr,
              style: AppText.caption(context).copyWith(
                color: colors.inkMuted,
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
        ),
        if (canAddMore || photos.isNotEmpty) const SizedBox(height: AppSpace.sm),
        if (canAddMore || photos.isNotEmpty) SizedBox(
          height: 88,
          child: ListView(
            scrollDirection: Axis.horizontal,
            children: [
              if (canAddMore)
                Padding(
                  padding: const EdgeInsetsDirectional.only(end: 10),
                  child: InkWell(
                    key: const Key('wo_photo_add_btn'),
                    onTap: () => _showSourcePicker(context),
                    borderRadius: AppRadius.mdAll,
                    child: Container(
                      width: 84,
                      height: 84,
                      decoration: BoxDecoration(
                        color: colors.brand.withValues(alpha: 0.10),
                        borderRadius: AppRadius.mdAll,
                        border: Border.all(
                          color: colors.brand.withValues(alpha: 0.45),
                        ),
                      ),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(
                            Icons.add_a_photo_rounded,
                            color: colors.brand,
                            size: 24,
                          ),
                          const SizedBox(height: 4),
                          Text(
                            context.tr('wo_photos_add'),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: AppText.caption(context).copyWith(
                              color: colors.brand,
                              fontSize: 10.5,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              for (var i = 0; i < photos.length; i++)
                Padding(
                  padding: const EdgeInsetsDirectional.only(end: 10),
                  child: _PhotoThumbTile(
                    item: photos[i],
                    onTap: onTapPhoto != null
                        ? () => onTapPhoto!(photos[i])
                        : null,
                    onRemove: (editable && onRemove != null)
                        ? () => onRemove!(i)
                        : null,
                    onRetry: onRetry != null ? () => onRetry!(i) : null,
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

class _PhotoThumbTile extends StatelessWidget {
  final PendingPhotoItem item;
  final VoidCallback? onTap;
  final VoidCallback? onRemove;
  final VoidCallback? onRetry;

  const _PhotoThumbTile({
    required this.item,
    this.onTap,
    this.onRemove,
    this.onRetry,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: item.state == PhotoUploadState.failed ? onRetry : onTap,
      child: SizedBox(
        width: 84,
        height: 84,
        child: Stack(
          fit: StackFit.expand,
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(14),
              child: _buildImage(context),
            ),
            if (item.phase != null)
              PositionedDirectional(
                bottom: 4,
                start: 4,
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                  decoration: BoxDecoration(
                    color: item.phase == 'after' ? const Color(0xFF0B5F43) : const Color(0xFF9B1C1C),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    context.isArabic ? (item.phase == 'after' ? 'بعد' : 'قبل') : (item.phase == 'after' ? 'After' : 'Before'),
                    style: AppText.caption(context).copyWith(color: Colors.white, fontSize: 10.5, fontWeight: FontWeight.w700),
                  ),
                ),
              ),
            if (item.state == PhotoUploadState.uploading)
              Container(
                decoration: BoxDecoration(
                  color: Colors.black.withValues(alpha: 0.52),
                  borderRadius: BorderRadius.circular(14),
                ),
                alignment: Alignment.center,
                child: SizedBox(
                  width: 28,
                  height: 28,
                  child: CircularProgressIndicator(
                    value: item.progress > 0 ? item.progress : null,
                    strokeWidth: 2.8,
                    color: Colors.white,
                  ),
                ),
              ),
            if (item.state == PhotoUploadState.failed)
              Container(
                key: Key('wo_photo_retry_${item.id}'),
                decoration: BoxDecoration(
                  color: Colors.black.withValues(alpha: 0.62),
                  borderRadius: AppRadius.mdAll,
                  border: Border.all(
                    color: CmmsColors.of(context).danger,
                    width: 1.5,
                  ),
                ),
                alignment: Alignment.center,
                child: IconButton(
                  tooltip: context.tr('wo_photos_retry'),
                  icon: const Icon(
                    Icons.refresh_rounded,
                    color: Colors.white,
                    size: 26,
                  ),
                  onPressed: onRetry,
                ),
              ),
            if (onRemove != null && item.state != PhotoUploadState.uploading)
              PositionedDirectional(
                top: 4,
                end: 4,
                child: GestureDetector(
                  onTap: onRemove,
                  child: Container(
                    width: 22,
                    height: 22,
                    decoration: BoxDecoration(
                      color: Colors.black.withValues(alpha: 0.7),
                      shape: BoxShape.circle,
                    ),
                    child: const Icon(
                      Icons.close_rounded,
                      color: Colors.white,
                      size: 14,
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildImage(BuildContext context) {
    if (item.localPath != null && File(item.localPath!).existsSync()) {
      return Image.file(
        File(item.localPath!),
        fit: BoxFit.cover,
        errorBuilder: (_, __, ___) => _placeholder(context),
      );
    }
    if (item.remoteUrl != null && item.remoteUrl!.isNotEmpty) {
      return Image.network(
        item.remoteUrl!,
        fit: BoxFit.cover,
        errorBuilder: (_, __, ___) => _placeholder(context),
      );
    }
    return _placeholder(context);
  }

  Widget _placeholder(BuildContext context) {
    final colors = CmmsColors.of(context);
    return Container(
      color: colors.surfaceAlt,
      alignment: Alignment.center,
      child: Icon(Icons.image_outlined, color: colors.inkMuted, size: 28),
    );
  }
}

/// Work-order detail photos widget: loads remote photos from
/// `work_order_attachments` (signed URLs) and lets authorized users add new
/// photos with per-photo upload progress and retry on failure.
class WoPhotosSection extends StatefulWidget {
  final String workOrderId;
  final bool canUpload;

  const WoPhotosSection({
    super.key,
    required this.workOrderId,
    this.canUpload = true,
  });

  @override
  State<WoPhotosSection> createState() => _WoPhotosSectionState();
}

class _WoPhotosSectionState extends State<WoPhotosSection> {
  static const _uuid = Uuid();
  final List<PendingPhotoItem> _items = [];

  /// Sounds added while repairing, by their place on the server.
  List<String> _sounds = const [];
  bool _loading = true;
  RealtimeChannel? _channel;

  @override
  void initState() {
    super.initState();
    _loadRemotePhotos();
    _subscribeRealtime();
  }

  SupabaseClient? _trySupabase() {
    try {
      return Supabase.instance.client;
    } catch (_) {
      return null;
    }
  }

  void _subscribeRealtime() {
    final client = _trySupabase();
    if (client == null) return;
    _channel = client
        .channel('mobile-wo-photos-${widget.workOrderId}')
        .onPostgresChanges(
          event: PostgresChangeEvent.insert,
          schema: 'public',
          table: 'work_order_attachments',
          filter: PostgresChangeFilter(
            type: PostgresChangeFilterType.eq,
            column: 'work_order_id',
            value: widget.workOrderId,
          ),
          callback: (_) => _loadRemotePhotos(),
        )
        .subscribe();
  }

  Future<void> _loadRemotePhotos() async {
    final client = _trySupabase();
    if (client == null) {
      if (mounted) setState(() => _loading = false);
      return;
    }
    try {
      final rows = await client
          .from('work_order_attachments')
          .select()
          .eq('work_order_id', widget.workOrderId)
          .order('created_at', ascending: true);
      final attachmentService = AttachmentService(client: client);
      final remoteItems = <PendingPhotoItem>[];
      final sounds = <String>[];
      for (final row in (rows as List)) {
        final map = Map<String, dynamic>.from(row as Map);
        final path = map['storage_path'] as String;
        if (map['kind'] == 'voice') {
          sounds.add(path);
          continue;
        }
        String? signed;
        try {
          signed = await attachmentService.getSignedUrl(path);
        } catch (_) {}
        remoteItems.add(
          PendingPhotoItem(
            id: map['id'] as String,
            storagePath: path,
            remoteUrl: signed,
            state: PhotoUploadState.uploaded,
            phase: map['phase'] as String?,
          ),
        );
      }
      if (!mounted) return;
      final localPending = _items
          .where((p) => p.state != PhotoUploadState.uploaded)
          .toList();
      setState(() {
        _items
          ..clear()
          ..addAll(remoteItems)
          ..addAll(localPending);
        _sounds = sounds;
        _loading = false;
      });
    } catch (_) {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _uploadPhotoItem(String itemId) async {
    final idx = _items.indexWhere((e) => e.id == itemId);
    if (idx == -1) return;
    final item = _items[idx];
    if (item.localPath == null) return;

    setState(() {
      _items[idx] = item.copyWith(
        state: PhotoUploadState.uploading,
        progress: 0.25,
      );
    });

    final author = queueAuthorId();
    final client = _trySupabase();
    if (client == null) {
      _markFailedAndQueue(itemId, author);
      return;
    }

    try {
      final service = AttachmentService(client: client);
      final cmdId = _uuid.v4();
      final storagePath = await service.uploadPhoto(
        widget.workOrderId,
        File(item.localPath!),
        storagePath: item.storagePath,
        upsert: true,
      ).timeout(const Duration(minutes: 2));
      // Linked also when the page was left meanwhile, or the photo would belong to nothing.
      final midIdx = _items.indexWhere((e) => e.id == itemId);
      if (midIdx != -1) {
        // Kept also then: a second try goes to the same place, not beside it.
        _items[midIdx] = _items[midIdx].copyWith(storagePath: storagePath, progress: 0.8);
        if (mounted) setState(() {});
      }
      // Another person signed in meanwhile: it waits for its own one.
      if (queueAuthorId() != author) {
        await _markFailedAndQueue(itemId, author);
        return;
      }
      await client.rpc(
        'rpc_add_work_order_attachment',
        params: {
          'p_command_id': cmdId,
          'p_wo_id': widget.workOrderId,
          'p_storage_path': storagePath,
          'p_kind': 'photo',
        },
      ).timeout(const Duration(seconds: 15));
      if (!mounted) return;
      final signed = await service.getSignedUrl(storagePath).timeout(const Duration(seconds: 15));
      if (!mounted) return;
      final doneIdx = _items.indexWhere((e) => e.id == itemId);
      if (doneIdx != -1) {
        setState(() {
          _items[doneIdx] = _items[doneIdx].copyWith(
            remoteUrl: signed,
            storagePath: storagePath,
            state: PhotoUploadState.uploaded,
            progress: 1.0,
          );
        });
      }
    } catch (_) {
      _markFailedAndQueue(itemId, author);
    }
  }

  Future<void> _markFailedAndQueue(String itemId, String? author) async {
    final idx = _items.indexWhere((e) => e.id == itemId);
    if (idx == -1) return;
    final item = _items[idx];
    if (mounted) {
      setState(() {
        _items[idx] = item.copyWith(
          state: PhotoUploadState.failed,
          progress: 0,
        );
      });
    }
    if (item.localPath != null && getIt.isRegistered<OutboxLocalDataSource>()) {
      final cmd = WorkOrderOutboxFactory.addAttachment(
        widget.workOrderId,
        localPath: item.localPath!,
        storagePath: item.storagePath,
      ).copyWith(ownerId: author);
      await getIt<OutboxLocalDataSource>().enqueue(cmd);
      if (getIt.isRegistered<OutboxSyncEngine>()) {
        getIt<OutboxSyncEngine>().syncNow();
      }
    }
  }

  void _openLightbox(PendingPhotoItem item) {
    showDialog<void>(
      context: context,
      builder: (ctx) => Dialog(
        backgroundColor: Colors.black,
        insetPadding: const EdgeInsets.all(12),
        child: Stack(
          children: [
            InteractiveViewer(
              child: Center(
                child:
                    item.localPath != null && File(item.localPath!).existsSync()
                    ? Image.file(File(item.localPath!), fit: BoxFit.contain)
                    : (item.remoteUrl != null
                          ? Image.network(item.remoteUrl!, fit: BoxFit.contain)
                          : const SizedBox.shrink()),
              ),
            ),
            PositionedDirectional(
              top: 8,
              end: 8,
              child: IconButton(
                icon: const Icon(Icons.close_rounded, color: Colors.white),
                onPressed: () => Navigator.of(ctx).pop(),
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  void dispose() {
    final client = _trySupabase();
    if (client != null && _channel != null) {
      client.removeChannel(_channel!);
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_loading && _items.isEmpty) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 8),
        child: Center(
          child: SizedBox(
            width: 20,
            height: 20,
            child: CircularProgressIndicator(strokeWidth: 2),
          ),
        ),
      );
    }
    final photos = PhotoPickerRow(
      photos: _items,
      editable: widget.canUpload,
      onPhotoAdded: (path) {
        final item = PendingPhotoItem(
          id: _uuid.v4(),
          localPath: path,
          state: PhotoUploadState.idle,
        );
        setState(() => _items.add(item));
        _uploadPhotoItem(item.id);
      },
      onRetry: (index) => _uploadPhotoItem(_items[index].id),
      onTapPhoto: _openLightbox,
    );
    if (_sounds.isEmpty) return photos;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        photos,
        for (final path in _sounds) ...[
          const SizedBox(height: AppSpace.sm + 4),
          VoiceNoteRecorderWidget(
            key: ValueKey(path),
            label: context.tr('cwo_voice_repair_label'),
            initialAudioUrl: path,
            isEditable: false,
            bare: true,
            onAudioUrlChanged: (_) {},
          ),
        ],
      ],
    );
  }
}
