import 'package:hive/hive.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../config/app_config.dart';
import '../database/hive_boxes.dart';

/// True only when the server has refused this session. A dead network, a
/// timeout or a failing server never signs anybody out.
bool endsSession(Object error) {
  if (error is AuthRetryableFetchException) return false;
  if (error is AuthSessionMissingException) return true;
  if (error is! AuthException) return false;
  const refused = {
    'refresh_token_not_found',
    'refresh_token_already_used',
    'session_not_found',
    'user_banned',
  };
  if (refused.contains(error.code)) return true;
  return const {'401', '403', '404'}.contains(error.statusCode);
}

/// A phone session lasts until the shift changes. The admin sets when each
/// shift starts; the last copy is kept so the rule also works on a cold start.
class ShiftSession {
  ShiftSession._();
  static final ShiftSession instance = ShiftSession._();

  /// Signing in this close before a change counts for the shift that starts.
  static const Duration arrivalGrace = Duration(minutes: 30);
  static const Duration warning = Duration(seconds: 60);
  static const List<int> defaultStarts = [7 * 60 + 30, 15 * 60 + 30, 23 * 60 + 30];

  static const String _signedInKey = 'shift_signed_in_ms';
  static const String _startsKey = 'shift_starts';

  DateTime? _signedIn;

  Box<dynamic>? get _box =>
      Hive.isBoxOpen(HiveBoxes.settingsBox) ? Hive.box(HiveBoxes.settingsBox) : null;

  /// The first shift change after [signedIn], in the phone's own time.
  static DateTime endOfShift(DateTime signedIn, List<int> starts) {
    final from = signedIn.add(arrivalGrace);
    final times = [...starts]..sort();
    for (var day = 0;; day++) {
      for (final m in times) {
        final change = DateTime(from.year, from.month, from.day + day, m ~/ 60, m % 60);
        if (change.isAfter(from)) return change;
      }
    }
  }

  List<int> get starts {
    final config = AppConfig.instance;
    if (config.isLoaded) {
      final now = [
        for (var i = 0; i < defaultStarts.length; i++)
          config.shiftStart('shift${i + 1}', defaultStarts[i]),
      ];
      _box?.put(_startsKey, now);
      return now;
    }
    final saved = _box?.get(_startsKey);
    return saved is List && saved.isNotEmpty ? saved.cast<int>() : defaultStarts;
  }

  DateTime? get signedIn {
    if (_signedIn != null) return _signedIn;
    final ms = _box?.get(_signedInKey);
    return ms is int ? _signedIn = DateTime.fromMillisecondsSinceEpoch(ms) : null;
  }

  Future<void> begin([DateTime? at]) async {
    _signedIn = at ?? DateTime.now();
    await _box?.put(_signedInKey, _signedIn!.millisecondsSinceEpoch);
  }

  Future<void> end() async {
    _signedIn = null;
    await _box?.delete(_signedInKey);
  }

  /// When this session is over, or null if nobody is signed in.
  DateTime? get endsAt {
    final since = signedIn;
    return since == null ? null : endOfShift(since, starts);
  }

  bool isOver({DateTime? now}) {
    final end = endsAt;
    return end != null && !(now ?? DateTime.now()).isBefore(end);
  }
}
