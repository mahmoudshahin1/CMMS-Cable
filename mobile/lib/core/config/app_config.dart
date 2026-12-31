import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:hive/hive.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../database/hive_boxes.dart';

/// A fault people pick instead of typing.
class CommonFault {
  final String kind;
  final String ar;
  final String en;
  const CommonFault({required this.kind, required this.ar, required this.en});

  String label(bool isArabic) => isArabic || en.isEmpty ? ar : en;
}

/// One kind of day in the attendance sheet; [group] is what it counts as.
class DayKind {
  final String code;
  final String ar;
  final String en;
  final String group;
  const DayKind({required this.code, required this.ar, required this.en, required this.group});

  String label(bool isArabic) => isArabic || en.isEmpty ? ar : en;
}

/// What the admin has set up, and what the signed-in person may do.
///
/// The server enforces all of it. The app reads it to show the right buttons,
/// names and lists, and keeps the last copy for when there is no connection.
/// Until a first copy arrives every question has the built-in answer.
class AppConfig extends ChangeNotifier {
  AppConfig._();
  static final AppConfig instance = AppConfig._();
  static const _cacheKey = 'app_config';

  Map<String, dynamic>? _data;
  String? _userId;
  Timer? _soon;

  bool get isLoaded => _data != null;
  bool get isAdmin => _data?['is_admin'] == true;
  bool get showAttendance => _data?['attendance'] == true;

  /// Some kind of request is open to this person.
  bool get requestsOpen => _data?['requests_open'] == true;

  /// The built-in role this person's role works like.
  String? get actsAs => _data?['acts_as'] as String?;

  /// May this person do [action]? [orElse] is the built-in rule, used before the first copy.
  bool can(String action, {required bool orElse}) =>
      isLoaded ? (_data!['permissions'] as List? ?? const []).contains(action) : orElse;

  static const _leads = {'SUPERVISOR', 'MAINTENANCE_SUPERVISOR', 'MAINTENANCE_ENGINEER', 'PLANT_MANAGER', 'ADMIN'};

  /// The roles a lead picks from when giving out repair work; leads themselves are left out.
  List<String> get workerRoles =>
      [for (final r in (_data?['can_do_work'] as List? ?? const [])) if (!_leads.contains('$r')) '$r'];

  dynamic _setting(String key) {
    final raw = (_data?['settings'] as Map?)?[key];
    if (raw is! String) return null;
    try {
      return jsonDecode(raw);
    } on FormatException {
      return raw;
    }
  }

  Map<String, dynamic> _map(String key) {
    final value = _setting(key);
    return value is Map ? Map<String, dynamic>.from(value) : const {};
  }

  List<CommonFault> get commonFaults => [
        for (final f in (_setting('common_faults') as List? ?? const []))
          if (f is Map) CommonFault(kind: '${f['kind']}', ar: '${f['ar']}', en: '${f['en'] ?? ''}'),
      ];
  List<String> get internalStopReasons =>
      [for (final r in (_setting('internal_stop_reasons') as List? ?? const [])) '$r'];

  /// off, trial or on.
  String get internalStops => '${_map('features')['internal_stops'] ?? 'trial'}';

  /// Whether a lead can give a fault to a technician; the admin switches it.
  bool get technicianAssign => _map('features')['technician_assign'] != 'off';

  /// off, optional or required.
  String get testRun => '${_map('order_flow')['test_run'] ?? 'optional'}';
  bool get requireRootCause => _map('order_flow')['require_root_cause'] != false;
  bool get requireFailureCode => _map('order_flow')['require_failure_code'] == true;
  bool get reviewerMustDiffer => _map('order_flow')['reviewer_must_differ'] != false;

  bool get allowPendingParts => _map('order_flow')['allow_pending_parts'] != false;

  /// More than the book says is in the store is refused.
  bool get stockStopsAtZero => _map('stock')['over_issue'] == 'block';

  /// The admin's own name for a step of the report, or null.
  String? stepName(String status, bool isArabic) {
    final name = ((_map('order_flow')['names'] as Map?)?[status] as Map?)?[isArabic ? 'ar' : 'en'];
    return name is String && name.trim().isNotEmpty ? name.trim() : null;
  }

  /// Minutes after midnight when a shift starts.
  int shiftStart(String shift, int orElse) {
    final parts = '${_map('shifts')[shift] ?? ''}'.split(':');
    final h = int.tryParse(parts.first), m = parts.length > 1 ? int.tryParse(parts[1]) : null;
    return h == null || m == null ? orElse : h * 60 + m;
  }

  int get monthStartDay => (_map('attendance')['month_start_day'] as num?)?.toInt() ?? 17;
  List<int> get restDays => [for (final d in (_map('attendance')['rest_days'] as List? ?? const [5])) (d as num).toInt()];
  bool get attendanceOnTrial => _map('attendance')['status'] == 'trial';
  List<DayKind> get dayKinds => [
        for (final k in (_map('attendance')['kinds'] as List? ?? const []))
          if (k is Map) DayKind(code: '${k['code']}', ar: '${k['ar']}', en: '${k['en'] ?? ''}', group: '${k['group']}'),
      ];

  /// Reads the settings for the signed-in person; keeps the last copy if the server is out of reach.
  Future<void> refresh(String userId) async {
    _userId = userId;
    try {
      final data = await Supabase.instance.client.rpc('rpc_app_config').timeout(const Duration(seconds: 4));
      if (data is Map) {
        _data = Map<String, dynamic>.from(data);
        await _box?.put(_cacheKey, jsonEncode({'user': userId, 'data': data}));
        notifyListeners();
        return;
      }
    } catch (e) {
      debugPrint('⚠️ AppConfig: could not read the settings: $e');
    }
    loadCached(userId);
  }

  /// The last copy kept on the phone for [userId], without asking the server.
  void loadCached(String userId) {
    _userId = userId;
    final cached = _box?.get(_cacheKey);
    if (cached is! String) return;
    final copy = jsonDecode(cached) as Map<String, dynamic>;
    // Somebody else's permissions are never reused.
    _data = copy['user'] == userId ? Map<String, dynamic>.from(copy['data'] as Map) : null;
    notifyListeners();
  }

  /// Reads the settings again for whoever is signed in.
  Future<void> refreshAgain() async {
    final id = _userId;
    if (id != null) await refresh(id);
  }

  /// The same, a few seconds later: one change reaches every phone at once, so they spread out.
  void refreshSoon() {
    _soon?.cancel();
    _soon = Timer(Duration(milliseconds: 500 + Random().nextInt(5000)), refreshAgain);
  }

  Future<void> clear() async {
    _soon?.cancel();
    _userId = null;
    _data = null;
    await _box?.delete(_cacheKey);
    notifyListeners();
  }

  Box? get _box => Hive.isBoxOpen(HiveBoxes.settingsBox) ? Hive.box(HiveBoxes.settingsBox) : null;

  @visibleForTesting
  void setForTest(Map<String, dynamic>? data) {
    _data = data;
    notifyListeners();
  }
}
