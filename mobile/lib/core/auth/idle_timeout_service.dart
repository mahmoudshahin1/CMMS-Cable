import 'package:flutter/foundation.dart';
import 'package:hive/hive.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../database/hive_boxes.dart';

/// Tracks user inactivity and syncs `idle_timeout_minutes` from `public.app_settings`.
///
/// - `'0'` disables automatic sign-out.
/// - Fallback when offline / unreadable: `60` minutes.
/// - Persists `last_interaction_ms` to Hive `settingsBox` (throttled to every 5s)
///   so backgrounding or killing the app still enforces the inactivity window.
class IdleTimeoutService {
  IdleTimeoutService._();

  static final IdleTimeoutService instance = IdleTimeoutService._();

  static const String settingKey = 'idle_timeout_minutes';
  static const int defaultTimeoutMinutes = 60;
  static const int warningLeadSeconds = 60;
  static const Duration persistThrottle = Duration(seconds: 5);

  static const String _hiveTimeoutKey = 'idle_timeout_minutes';
  static const String _hiveLastInteractionKey = 'idle_last_interaction_ms';

  final ValueNotifier<int> timeoutMinutes =
      ValueNotifier<int>(defaultTimeoutMinutes);

  DateTime _lastInteraction = DateTime.now();
  DateTime? _lastPersistedAt;
  bool _loadedFromCache = false;

  DateTime get lastInteraction => _lastInteraction;

  Box<dynamic>? _settingsBoxOrNull() {
    try {
      if (Hive.isBoxOpen(HiveBoxes.settingsBox)) {
        return Hive.box(HiveBoxes.settingsBox);
      }
    } catch (_) {}
    return null;
  }

  /// Loads cached timeout and last-interaction timestamp from disk.
  void loadCached() {
    if (_loadedFromCache) return;
    _loadedFromCache = true;
    final box = _settingsBoxOrNull();
    if (box == null) return;

    final rawTimeout = box.get(_hiveTimeoutKey);
    if (rawTimeout != null) {
      final parsed = int.tryParse(rawTimeout.toString().trim());
      if (parsed != null) {
        timeoutMinutes.value = parsed <= 0 ? 0 : parsed;
      }
    }

    final rawLastMs = box.get(_hiveLastInteractionKey);
    if (rawLastMs is int && rawLastMs > 0) {
      _lastInteraction = DateTime.fromMillisecondsSinceEpoch(rawLastMs);
    }
  }

  /// Fetches `idle_timeout_minutes` from `public.app_settings` and caches it.
  Future<void> refreshFromServer() async {
    loadCached();
    try {
      final client = Supabase.instance.client;
      if (client.auth.currentSession == null) return;
      final row = await client
          .from('app_settings')
          .select('value')
          .eq('key', settingKey)
          .maybeSingle()
          .timeout(const Duration(seconds: 4));
      if (row != null && row['value'] != null) {
        applyRawValue(row['value'].toString());
      }
    } catch (_) {
      // Keep cached value or default fallback (60 minutes).
    }
  }

  /// Applies a raw string value (from query or Realtime `app_settings` event).
  void applyRawValue(String? raw) {
    final parsed = int.tryParse((raw ?? '').trim());
    final normalized =
        parsed == null ? defaultTimeoutMinutes : (parsed <= 0 ? 0 : parsed);
    timeoutMinutes.value = normalized;
    final box = _settingsBoxOrNull();
    if (box != null) {
      box.put(_hiveTimeoutKey, normalized);
    }
  }

  /// Records a pointer/keyboard interaction, throttling disk writes to 5s.
  void recordInteraction({bool forcePersist = false}) {
    final now = DateTime.now();
    _lastInteraction = now;
    if (forcePersist ||
        _lastPersistedAt == null ||
        now.difference(_lastPersistedAt!) >= persistThrottle) {
      _lastPersistedAt = now;
      final box = _settingsBoxOrNull();
      if (box != null) {
        box.put(_hiveLastInteractionKey, now.millisecondsSinceEpoch);
      }
    }
  }

  /// Resets the last-interaction timestamp on a fresh successful login.
  void resetOnFreshLogin() {
    _loadedFromCache = true;
    recordInteraction(forcePersist: true);
  }

  /// True if inactivity timeout is enabled (`> 0`) and has elapsed.
  bool isExpired({DateTime? now}) {
    loadCached();
    final mins = timeoutMinutes.value;
    if (mins <= 0) return false;
    final current = now ?? DateTime.now();
    return current.difference(_lastInteraction) >= Duration(minutes: mins);
  }

  /// Remaining seconds until auto sign-out, or `null` when timeout is disabled (`0`).
  int? remainingSeconds({DateTime? now}) {
    loadCached();
    final mins = timeoutMinutes.value;
    if (mins <= 0) return null;
    final elapsed = (now ?? DateTime.now()).difference(_lastInteraction).inSeconds;
    return (mins * 60) - elapsed;
  }

  @visibleForTesting
  void resetForTest({
    int timeout = defaultTimeoutMinutes,
    DateTime? lastInteraction,
  }) {
    _loadedFromCache = true;
    timeoutMinutes.value = timeout;
    _lastInteraction = lastInteraction ?? DateTime.now();
    _lastPersistedAt = null;
  }
}
