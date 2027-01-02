import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:hive/hive.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:uuid/uuid.dart';

import '../../core/auth/shift_session.dart';
import '../../core/config/supabase_config.dart';
import '../../core/database/hive_boxes.dart';

/// The phones have no internet, so a small Android service asks the factory server
/// for notifications while the app is closed. This starts it at sign-in and ends it
/// at sign-out; the server ends it by itself when the shift changes.
class PhoneWatch {
  PhoneWatch._();

  static final PhoneWatch instance = PhoneWatch._();

  static const MethodChannel _channel = MethodChannel('cmms/watch');
  static const String _deviceKey = 'phone_watch_device';
  static const String _secretKey = 'phone_watch_secret';
  static const Duration _retryEvery = Duration(seconds: 60);

  /// Called when a notification shown by the service is tapped. The order is empty for a notice about something else.
  void Function(String workOrderId, String? notificationId)? onOpen;

  /// A tap that arrived before the person was signed in.
  Map<String, Object?>? _held;

  /// Whether this sign-in has had the server's answer once. Only after that is a
  /// later start a renewal, which gives way to a newer phone.
  bool _claimed = false;
  bool _wanted = false;
  bool _running = false;
  bool _arabic = true;
  DateTime? _tried;

  /// The end of the session the server was told, and a count of sign-ins so a
  /// slow answer for an earlier one is dropped.
  int? _sentEnd;
  int _generation = 0;

  bool get _supported =>
      !kIsWeb &&
      defaultTargetPlatform == TargetPlatform.android &&
      SupabaseConfig.isConfigured &&
      Hive.isBoxOpen(HiveBoxes.settingsBox);

  void listen() {
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'openOrder') _open(call.arguments);
    });
  }

  void hold(String workOrderId, String? notificationId) => _held = {'order': workOrderId, 'id': notificationId};

  /// The notification the app was opened from, if it was closed.
  Future<void> takeInitialOrder() async {
    final held = _held;
    _held = null;
    if (held != null) return _open(held);
    if (!_supported) return;
    try {
      _open(await _channel.invokeMethod<Object?>('takeOrder'));
    } catch (e) {
      debugPrint('phone watch: $e');
    }
  }

  void _open(Object? arguments) {
    if (arguments is! Map) return;
    final order = arguments['order'];
    final id = arguments['id'] as String?;
    if (order is String && (order.isNotEmpty || id != null)) onOpen?.call(order, id);
  }

  Future<void> start({required bool isArabic}) async {
    _wanted = true;
    _running = false;
    _generation++;
    _arabic = isArabic;
    _claimed = false;
    await _start();
  }

  /// After a start that did not get through (no network yet, or the app was hidden),
  /// a service that was stopped, or a change to when the shift ends.
  Future<void> retry() async {
    if (!_wanted || !_supported) return;
    final last = _tried;
    if (last != null && DateTime.now().difference(last) < _retryEvery) return;
    // Past the end of the shift there is nothing to watch; sign-out is on its way.
    final end = ShiftSession.instance.endsAt();
    if (end != null && !end.isAfter(DateTime.now())) return;
    if (_running && _sentEnd == end?.millisecondsSinceEpoch && await _alive()) return;
    await _start();
  }

  Future<bool> _alive() async {
    try {
      return await _channel.invokeMethod<bool>('alive') ?? false;
    } catch (e) {
      debugPrint('phone watch: $e');
      return false;
    }
  }

  Future<void> _start() async {
    if (!_supported) return;
    _tried = DateTime.now();
    final generation = _generation;
    try {
      final box = Hive.box<dynamic>(HiveBoxes.settingsBox);
      var device = box.get(_deviceKey) as String?;
      if (device == null) {
        device = const Uuid().v4();
        await box.put(_deviceKey, device);
      }
      final end = ShiftSession.instance.endsAt();
      final Object? answer = await Supabase.instance.client.rpc('rpc_watch_device', params: {
        'p_device': device,
        'p_until': end?.toUtc().toIso8601String(),
        'p_again': _claimed,
      }).timeout(const Duration(seconds: 15));
      if (answer == null) {
        // The shift is over, or the person has signed in on another phone since.
        if (generation == _generation) _wanted = false;
        return;
      }
      final secret = answer as String;
      if (generation == _generation) _claimed = true;
      // Signed out, or somebody else in, while waiting for the server.
      if (!_wanted || generation != _generation) {
        await _forget(secret);
        return;
      }
      await box.put(_secretKey, secret);
      await _channel.invokeMethod<void>('start', {
        'until': (end ?? DateTime.now().add(const Duration(hours: 24))).millisecondsSinceEpoch,
        'url': SupabaseConfig.projectUrl,
        'key': SupabaseConfig.publishableKey,
        'secret': secret,
        'arabic': _arabic,
      });
      _sentEnd = end?.millisecondsSinceEpoch;
      _running = true;
    } catch (e) {
      debugPrint('phone watch: $e');
    }
  }

  Future<void> stop() async {
    _wanted = false;
    _running = false;
    _tried = null;
    _generation++;
    if (!_supported) return;
    try {
      final box = Hive.box<dynamic>(HiveBoxes.settingsBox);
      final secret = box.get(_secretKey) as String?;
      await box.delete(_secretKey);
      await _channel.invokeMethod<void>('stop');
      if (secret != null) await _forget(secret);
    } catch (e) {
      debugPrint('phone watch: $e');
    }
  }

  Future<void> _forget(String secret) async {
    try {
      await Supabase.instance.client
          .rpc('rpc_unwatch_device', params: {'p_secret': secret}).timeout(const Duration(seconds: 5));
    } catch (e) {
      // Out of reach: the server ends it at the shift change anyway.
      debugPrint('phone watch: $e');
    }
  }
}
