import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:uuid/uuid.dart';

import '../../../../../core/di/service_locator.dart';
import '../../../../../core/localization/app_strings.dart';
import '../../../../../core/sync/outbox/outbox_local_data_source.dart';
import '../../../../../core/sync/outbox/outbox_sync_engine.dart';
import '../../../../../core/theme/c_palette.dart';
import '../../../../../core/utils/bidi_text.dart';
import '../../../../../core/widgets/c_kit.dart';
import '../../../../auth/presentation/cubit/auth_cubit.dart';
import '../../../data/datasources/work_order_outbox_factory.dart';

/// Pure relative-time formatter for mobile comments in Arabic and English.
String formatMobileCommentTime(
  DateTime createdAt, {
  required bool isArabic,
  DateTime? now,
}) {
  final ref = (now ?? DateTime.now()).toUtc();
  final diff = ref.difference(createdAt.toUtc());
  final sec = diff.inSeconds < 0 ? 0 : diff.inSeconds;
  if (sec < 60) {
    return isArabic ? 'الآن' : 'Just now';
  }
  final min = sec ~/ 60;
  if (min < 60) {
    if (!isArabic) return '$min min ago';
    if (min == 1) return 'منذ دقيقة';
    if (min == 2) return 'منذ دقيقتين';
    if (min <= 10) return 'منذ $min دقائق';
    return 'منذ $min دقيقة';
  }
  final hr = min ~/ 60;
  if (hr < 24) {
    if (!isArabic) return '${hr}h ago';
    if (hr == 1) return 'منذ ساعة';
    if (hr == 2) return 'منذ ساعتين';
    if (hr <= 10) return 'منذ $hr ساعات';
    return 'منذ $hr ساعة';
  }
  final day = hr ~/ 24;
  if (day < 7) {
    if (!isArabic) return '${day}d ago';
    if (day == 1) return 'منذ يوم';
    if (day == 2) return 'منذ يومين';
    return 'منذ $day أيام';
  }
  final local = createdAt.toLocal();
  return '${local.year}-${local.month.toString().padLeft(2, '0')}-${local.day.toString().padLeft(2, '0')}';
}

class WoCommentItem {
  final String id;
  final String authorId;
  final String authorName;
  final String authorRole;
  final String body;
  final DateTime createdAt;
  final bool pendingOffline;

  const WoCommentItem({
    required this.id,
    required this.authorId,
    required this.authorName,
    required this.authorRole,
    required this.body,
    required this.createdAt,
    this.pendingOffline = false,
  });
}

class WoCommentsSection extends StatefulWidget {
  final String workOrderId;
  final List<WoCommentItem>? initialComments;
  final Future<bool> Function(String body)? onSendOverride;

  const WoCommentsSection({
    super.key,
    required this.workOrderId,
    this.initialComments,
    this.onSendOverride,
  });

  @override
  State<WoCommentsSection> createState() => _WoCommentsSectionState();
}

class _WoCommentsSectionState extends State<WoCommentsSection> {
  static const _uuid = Uuid();
  final TextEditingController _controller = TextEditingController();
  final ScrollController _scrollController = ScrollController();
  final List<WoCommentItem> _comments = [];
  bool _loading = true;
  bool _sending = false;
  RealtimeChannel? _channel;

  @override
  void initState() {
    super.initState();
    if (widget.initialComments != null) {
      _comments.addAll(widget.initialComments!);
      _loading = false;
      _scrollToBottom();
    } else {
      _loadComments();
      _subscribeRealtime();
    }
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
        .channel('mobile-wo-comments-${widget.workOrderId}')
        .onPostgresChanges(
          event: PostgresChangeEvent.insert,
          schema: 'public',
          table: 'work_order_comments',
          filter: PostgresChangeFilter(
            type: PostgresChangeFilterType.eq,
            column: 'work_order_id',
            value: widget.workOrderId,
          ),
          callback: (_) => _loadComments(),
        )
        .subscribe();
  }

  void _scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scrollController.hasClients) {
        _scrollController.animateTo(
          _scrollController.position.maxScrollExtent,
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOut,
        );
      }
    });
  }

  Future<void> _loadComments() async {
    final client = _trySupabase();
    if (client == null) {
      if (mounted) setState(() => _loading = false);
      return;
    }
    try {
      final rows = await client
          .from('work_order_comments')
          .select('id, author_id, body, created_at')
          .eq('work_order_id', widget.workOrderId)
          .order('created_at', ascending: true);

      final list = (rows as List)
          .map((r) => Map<String, dynamic>.from(r as Map))
          .toList();
      final authorIds = list
          .map((r) => r['author_id'] as String?)
          .whereType<String>()
          .toSet()
          .toList();

      final profiles = <String, Map<String, String>>{};
      if (authorIds.isNotEmpty) {
        final pRows = await client
            .from('user_profiles')
            .select('id, full_name, role')
            .inFilter('id', authorIds);
        for (final p in (pRows as List)) {
          final m = Map<String, dynamic>.from(p as Map);
          profiles[m['id'] as String] = {
            'name': (m['full_name'] as String?) ?? '',
            'role': (m['role'] as String?) ?? '',
          };
        }
      }

      if (!mounted) return;
      final loaded = list.map((r) {
        final authorId = (r['author_id'] as String?) ?? '';
        final prof = profiles[authorId];
        return WoCommentItem(
          id: r['id'] as String,
          authorId: authorId,
          authorName: (prof?['name']?.isNotEmpty ?? false)
              ? prof!['name']!
              : (authorId.length > 8 ? authorId.substring(0, 8) : authorId),
          authorRole: prof?['role'] ?? '',
          body: (r['body'] as String?) ?? '',
          createdAt:
              DateTime.tryParse((r['created_at'] as String?) ?? '') ??
              DateTime.now(),
        );
      }).toList();

      final pending = _comments.where((c) => c.pendingOffline).toList();
      setState(() {
        _comments
          ..clear()
          ..addAll(loaded)
          ..addAll(pending);
        _loading = false;
      });
      _scrollToBottom();
    } catch (_) {
      if (mounted) setState(() => _loading = false);
    }
  }

  String _roleLabel(BuildContext context, String rawRole) {
    final isAr = context.isArabic;
    switch (rawRole.toUpperCase()) {
      case 'ADMIN':
        return isAr ? 'مدير النظام' : 'Admin';
      case 'PLANT_MANAGER':
        return isAr ? 'مدير المصنع' : 'Plant Manager';
      case 'MAINTENANCE_SUPERVISOR':
      case 'SUPERVISOR':
        return isAr ? 'مشرف الصيانة' : 'Maintenance Supervisor';
      case 'PRODUCTION_SUPERVISOR':
        return isAr ? 'مشرف الإنتاج' : 'Production Supervisor';
      case 'MAINTENANCE_TECH':
      case 'TECHNICIAN':
        return isAr ? 'فني صيانة' : 'Maintenance Tech';
      case 'OPERATOR':
        return isAr ? 'مشغل' : 'Operator';
      default:
        return rawRole;
    }
  }

  Future<void> _send() async {
    final body = _controller.text.trim();
    if (body.isEmpty || _sending) return;
    setState(() => _sending = true);

    bool sentOnline = false;
    try {
      if (widget.onSendOverride != null) {
        sentOnline = await widget.onSendOverride!(body);
      } else {
        final client = _trySupabase();
        if (client != null) {
          await client.from('work_order_comments').insert({
            'work_order_id': widget.workOrderId,
            'body': body,
          });
          sentOnline = true;
        }
      }
    } catch (_) {
      sentOnline = false;
    }

    if (!mounted) return;
    _controller.clear();

    if (sentOnline) {
      if (widget.initialComments == null) {
        await _loadComments();
      } else {
        _appendLocalComment(body, pendingOffline: false);
      }
    } else {
      _appendLocalComment(body, pendingOffline: true);
      if (getIt.isRegistered<OutboxLocalDataSource>()) {
        final cmd = WorkOrderOutboxFactory.addComment(
          widget.workOrderId,
          body: body,
        );
        await getIt<OutboxLocalDataSource>().enqueue(cmd);
        if (getIt.isRegistered<OutboxSyncEngine>()) {
          getIt<OutboxSyncEngine>().syncNow();
        }
      }
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(context.tr('wo_comments_queued'))),
        );
      }
    }

    if (mounted) setState(() => _sending = false);
  }

  void _appendLocalComment(String body, {required bool pendingOffline}) {
    String authorId = 'me';
    String authorName = context.isArabic ? 'أنت' : 'You';
    String authorRole = '';
    try {
      final user = context.read<AuthCubit>().currentUser;
      if (user != null) {
        authorId = user.id;
        authorName = user.name;
        authorRole = user.role.name;
      }
    } catch (_) {}

    setState(() {
      _comments.add(
        WoCommentItem(
          id: _uuid.v4(),
          authorId: authorId,
          authorName: authorName,
          authorRole: authorRole,
          body: body,
          createdAt: DateTime.now(),
          pendingOffline: pendingOffline,
        ),
      );
    });
    _scrollToBottom();
  }

  @override
  void dispose() {
    _controller.dispose();
    _scrollController.dispose();
    final client = _trySupabase();
    if (client != null && _channel != null) {
      client.removeChannel(_channel!);
    }
    super.dispose();
  }

  void _openAllCommentsSheet() {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
      ),
      builder: (sheetCtx) {
        return StatefulBuilder(
          builder: (ctx, setSheetState) {
            final bottomInset = MediaQuery.viewInsetsOf(ctx).bottom;
            return Padding(
              padding: EdgeInsets.fromLTRB(16, 12, 16, 16 + bottomInset),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          '${ctx.tr('wo_comments_title')} (${_comments.length})',
                          style: TextStyle(
                            color: cTitleColor(ctx),
                            fontSize: 16.5,
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                      ),
                      IconButton(
                        icon: const Icon(Icons.close_rounded),
                        onPressed: () => Navigator.of(ctx).pop(),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Expanded(
                    child: ListView.separated(
                      controller: _scrollController,
                      itemCount: _comments.length,
                      separatorBuilder: (_, __) => const SizedBox(height: 8),
                      itemBuilder: (itemCtx, i) =>
                          _buildCommentBubble(itemCtx, _comments[i]),
                    ),
                  ),
                  const SizedBox(height: 10),
                  _buildComposer(ctx, onSent: () => setSheetState(() {})),
                ],
              ),
            );
          },
        );
      },
    );
    _scrollToBottom();
  }

  Widget _buildCommentBubble(BuildContext ctx, WoCommentItem c) {
    final isAr = ctx.isArabic;
    final roleLabel = _roleLabel(ctx, c.authorRole);
    final isDark = Theme.of(ctx).brightness == Brightness.dark;
    return Container(
      padding: const EdgeInsets.all(11),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF152238) : const Color(0xFFF8FAFC),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: isDark
              ? Colors.white.withValues(alpha: 0.12)
              : const Color(0xFFE2E8F0),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      c.authorName,
                      style: TextStyle(
                        color: cTitleColor(ctx),
                        fontSize: 13,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    if (roleLabel.isNotEmpty)
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 7,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: CPalette.sky.withValues(alpha: 0.16),
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Text(
                          roleLabel,
                          style: TextStyle(
                            color: isDark ? Colors.white : CPalette.blue,
                            fontSize: 10.5,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(width: 6),
              Text(
                formatMobileCommentTime(c.createdAt, isArabic: isAr),
                style: TextStyle(
                  color: cMutedColor(ctx),
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            c.body,
            textDirection: textDirectionFor(c.body),
            style: TextStyle(
              color: cTitleColor(ctx),
              fontSize: 13.5,
              height: 1.4,
            ),
          ),
          if (c.pendingOffline) ...[
            const SizedBox(height: 6),
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(
                  Icons.cloud_off_rounded,
                  size: 13,
                  color: CPalette.medium,
                ),
                const SizedBox(width: 4),
                Text(
                  ctx.tr('wo_comments_queued'),
                  style: const TextStyle(
                    color: CPalette.medium,
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildComposer(BuildContext context, {VoidCallback? onSent}) {
    return Row(
      children: [
        Expanded(
          child: TextField(
            key: const Key('wo_comment_input'),
            controller: _controller,
            minLines: 1,
            maxLines: 3,
            style: TextStyle(color: cTitleColor(context), fontSize: 13.5),
            decoration: cInputDecoration(
              context,
              hint: context.tr('wo_comments_placeholder'),
            ),
            onSubmitted: (_) async {
              await _send();
              onSent?.call();
            },
          ),
        ),
        const SizedBox(width: 8),
        SizedBox(
          height: 46,
          width: 46,
          child: Material(
            color: CPalette.blue,
            borderRadius: BorderRadius.circular(12),
            child: InkWell(
              key: const Key('wo_comment_send_btn'),
              borderRadius: BorderRadius.circular(12),
              onTap: _sending
                  ? null
                  : () async {
                      await _send();
                      onSent?.call();
                    },
              child: _sending
                  ? const Center(
                      child: SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Colors.white,
                        ),
                      ),
                    )
                  : const Icon(
                      Icons.send_rounded,
                      color: Colors.white,
                      size: 20,
                    ),
            ),
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final visibleComments = _comments.length <= 3
        ? _comments
        : _comments.sublist(_comments.length - 3);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (_loading)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 12),
            child: Center(
              child: SizedBox(
                width: 20,
                height: 20,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
            ),
          )
        else if (_comments.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 10),
            child: Text(
              context.tr('wo_comments_empty'),
              style: TextStyle(
                color: cMutedColor(context),
                fontSize: 12.5,
                fontStyle: FontStyle.italic,
              ),
            ),
          )
        else ...[
          if (_comments.length > 3) ...[
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: TextButton.icon(
                key: const Key('wo_comments_view_all_btn'),
                onPressed: _openAllCommentsSheet,
                icon: const Icon(Icons.forum_outlined, size: 16),
                label: Text(
                  context.trArgs('wo_comments_view_all', {
                    'n': '${_comments.length}',
                  }),
                ),
              ),
            ),
            const SizedBox(height: 4),
          ],
          for (var i = 0; i < visibleComments.length; i++) ...[
            if (i > 0) const SizedBox(height: 8),
            _buildCommentBubble(context, visibleComments[i]),
          ],
        ],
        const SizedBox(height: 10),
        _buildComposer(context),
      ],
    );
  }
}
