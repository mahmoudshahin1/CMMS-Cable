import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// "2/1 09:05"
String shortTime(DateTime t) => '${t.day}/${t.month} ${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';

/// One line of the bell.
class AppNotification {
  final String id;
  final String kind;
  /// Empty when it is about something else: see [subject].
  final String workOrderId;

  /// "internal_stop" or "request", for the notice of a flow that is about no order.
  final String subject;
  final String subjectId;
  final String title;
  final String body;
  final DateTime createdAt;
  final DateTime? readAt;

  const AppNotification({
    required this.id,
    required this.kind,
    required this.workOrderId,
    this.subject = '',
    this.subjectId = '',
    required this.title,
    required this.body,
    required this.createdAt,
    this.readAt,
  });

  factory AppNotification.fromJson(Map<String, dynamic> json) => AppNotification(
        id: json['id'] as String,
        kind: json['kind'] as String? ?? '',
        workOrderId: json['work_order_id'] as String? ?? '',
        subject: json['subject'] as String? ?? '',
        subjectId: json['subject_id'] as String? ?? '',
        title: json['title'] as String? ?? '',
        body: json['body'] as String? ?? '',
        createdAt: DateTime.tryParse(json['created_at'] as String? ?? '')?.toLocal() ?? DateTime.now(),
        readAt: DateTime.tryParse(json['read_at'] as String? ?? '')?.toLocal(),
      );

  AppNotification read(DateTime at) => AppNotification(
        id: id, kind: kind, workOrderId: workOrderId, subject: subject, subjectId: subjectId, title: title, body: body, createdAt: createdAt, readAt: readAt ?? at,
      );

  /// A repair that somebody now has to start.
  bool get asksToStart => kind == 'new_order' || kind == 'transferred';

  /// A flow asks for this person's answer.
  bool get asksForAnswer => kind == 'flow_task';

  String label(bool isArabic) => switch (kind) {
        'new_order' => isArabic ? 'بلاغ جديد' : 'New fault',
        'transferred' => isArabic ? 'بلاغ اتحوّل ليكم' : 'Handed over to you',
        'done' => isArabic ? 'العطل خلص' : 'Repair finished',
        'came_back' => isArabic ? 'العطل رجع' : 'The fault is back',
        'flow_task' => isArabic ? 'مطلوب ردك' : 'Your answer is needed',
        _ => isArabic ? 'إشعار' : 'Notification',
      };
}

/// Where the rows come from; tests give their own.
abstract class NotificationSource {
  Stream<List<Map<String, dynamic>>> watch(String userId);
  Future<List<Map<String, dynamic>>> fetch(String userId);
  Future<void> markRead(List<String>? ids);
}

class SupabaseNotificationSource implements NotificationSource {
  SupabaseClient get _client => Supabase.instance.client;

  @override
  Stream<List<Map<String, dynamic>>> watch(String userId) => _client
      .from('notifications')
      .stream(primaryKey: ['id'])
      .eq('user_id', userId)
      .order('created_at', ascending: false)
      .limit(100);

  @override
  Future<List<Map<String, dynamic>>> fetch(String userId) async => List<Map<String, dynamic>>.from(
        await _client.from('notifications').select().eq('user_id', userId).order('created_at', ascending: false).limit(100),
      );

  @override
  Future<void> markRead(List<String>? ids) => _client.rpc('rpc_mark_notifications_read', params: {'p_ids': ids});
}

/// Keeps the signed-in person's notifications and says when new ones arrive.
class NotificationCenter extends ChangeNotifier {
  NotificationCenter({NotificationSource? source}) : _source = source ?? SupabaseNotificationSource();

  static final NotificationCenter instance = NotificationCenter();

  /// Unread ones this recent also pop up at sign-in: one shift.
  static const Duration popWindow = Duration(hours: 8);

  final NotificationSource _source;
  final Set<String> _seen = {};
  StreamSubscription<List<Map<String, dynamic>>>? _sub;
  Timer? _poll;
  String? _userId;

  List<AppNotification> items = const [];

  /// Called with the notifications that have not been shown yet.
  void Function(List<AppNotification> fresh)? onFresh;

  bool get active => _userId != null;
  int get unread => items.where((n) => n.readAt == null).length;

  /// Changes when a question arrives, or is answered by somebody.
  String get openQuestions => [for (final n in items) if (n.asksForAnswer && n.readAt == null) n.id].join(',');

  void start(String userId) {
    if (_userId == userId) return;
    stop();
    _userId = userId;
    try {
      _sub = _source.watch(userId).listen(
        (rows) {
          if (_userId == userId) apply(rows);
        },
        onError: (Object e) => debugPrint('notifications: $e'),
      );
    } catch (e) {
      // Without a server connection there is no bell.
      debugPrint('notifications: $e');
      _userId = null;
      return;
    }
    // In case the live connection drops without saying so.
    _poll = Timer.periodic(const Duration(seconds: 60), (_) => refresh());
    notifyListeners();
  }

  void stop() {
    _sub?.cancel();
    _sub = null;
    _poll?.cancel();
    _poll = null;
    _userId = null;
    _seen.clear();
    if (items.isNotEmpty) items = const [];
    notifyListeners();
  }

  Future<void> refresh() async {
    final userId = _userId;
    if (userId == null) return;
    try {
      final rows = await _source.fetch(userId);
      if (_userId == userId) apply(rows);
    } catch (e) {
      debugPrint('notifications: $e');
    }
  }

  void apply(List<Map<String, dynamic>> rows) {
    final next = rows.map(AppNotification.fromJson).toList()..sort((a, b) => b.createdAt.compareTo(a.createdAt));
    final recent = DateTime.now().subtract(popWindow);
    final fresh = [
      for (final n in next)
        if (n.readAt == null && !_seen.contains(n.id) && n.createdAt.isAfter(recent)) n,
    ];
    _seen.addAll(next.map((n) => n.id));
    items = next;
    notifyListeners();
    if (fresh.isNotEmpty) onFresh?.call(fresh);
  }

  /// Without ids: everything.
  Future<void> markRead([List<String>? ids]) async {
    final now = DateTime.now();
    // Also before the rows have loaded: what was opened does not pop up after.
    if (ids != null) _seen.addAll(ids);
    items = [for (final n in items) ids == null || ids.contains(n.id) ? n.read(now) : n];
    notifyListeners();
    try {
      await _source.markRead(ids);
    } catch (e) {
      // No connection: the next refresh shows them unread again.
      debugPrint('notifications: $e');
    }
  }
}
