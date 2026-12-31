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

  /// Called when a notification shown by the service is tapped.
  void Function(String workOrderId, String? notificationId)? onOpen;

  bool _wanted = false;
  bool _running = false;
  bool _arabic = true;
  DateTime? _tried;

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

  /// The notification the app was opened from, if it was closed.
  Future<void> takeInitialOrder() async {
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
    if (order is String && order.isNotEmpty) onOpen?.call(order, arguments['id'] as String?);
  }

  Future<void> start({required bool isArabic}) async {
    _wanted = true;
    _running = false;
    _arabic = isArabic;
    await _start();
  }

  /// After a start that did not get through (no network yet, or the app was hidden).
  Future<void> retry() async {
    if (!_wanted || _running) return;
    final last = _tried;
    if (last != null && DateTime.now().difference(last) < _retryEvery) return;
    await _start();
  }

  Future<void> _start() async {
    if (!_supported) return;
    _tried = DateTime.now();
    try {
      final box = Hive.box<dynamic>(HiveBoxes.settingsBox);
      var device = box.get(_deviceKey) as String?;
      if (device == null) {
        device = const Uuid().v4();
        await box.put(_deviceKey, device);
      }
      final secret = await Supabase.instance.client.rpc('rpc_watch_device', params: {
        'p_device': device,
        'p_until': ShiftSession.instance.endsAt()?.toUtc().toIso8601String(),
      }) as String;
      await box.put(_secretKey, secret);
      if (!_wanted) return stop();
      await _channel.invokeMethod<void>('start', {
        'url': SupabaseConfig.projectUrl,
        'key': SupabaseConfig.publishableKey,
        'secret': secret,
        'arabic': _arabic,
      });
      _running = true;
    } catch (e) {
      debugPrint('phone watch: $e');
    }
  }

  Future<void> stop() async {
    _wanted = false;
    _running = false;
    _tried = null;
    if (!_supported) return;
    try {
      final box = Hive.box<dynamic>(HiveBoxes.settingsBox);
      final secret = box.get(_secretKey) as String?;
      await box.delete(_secretKey);
      await _channel.invokeMethod<void>('stop');
      if (secret != null) {
        await Supabase.instance.client
            .rpc('rpc_unwatch_device', params: {'p_secret': secret}).timeout(const Duration(seconds: 5));
      }
    } catch (e) {
      // Out of reach: the server ends it at the shift change anyway.
      debugPrint('phone watch: $e');
    }
  }
}
