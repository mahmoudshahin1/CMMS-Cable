import 'package:hive/hive.dart';

import '../../../core/database/hive_boxes.dart';

/// Stops one phone from trying code after code: after [tries] wrong passwords
/// in [window], whoever's they were, it waits. The server locks each account on
/// its own; this is the brake for the device in the person's hand.
class DeviceLoginGuard {
  static const int tries = 10;
  static const Duration window = Duration(minutes: 10);
  static const String _key = 'wrong_sign_ins';

  final DateTime Function() _now;
  List<int> _memory = const [];

  DeviceLoginGuard({DateTime Function()? now}) : _now = now ?? DateTime.now;

  Box<dynamic>? get _box =>
      Hive.isBoxOpen(HiveBoxes.settingsBox) ? Hive.box(HiveBoxes.settingsBox) : null;

  List<int> _recent() {
    final stored = _box?.get(_key);
    final all = stored is List ? stored.whereType<int>().toList() : _memory;
    final now = _now().millisecondsSinceEpoch;
    // A time ahead of the clock (the clock was moved back) does not count.
    return all.where((at) => at <= now && now - at < window.inMilliseconds).toList();
  }

  /// Minutes still to wait, or 0 when this device may try.
  int get minutesLeft {
    final recent = _recent()..sort();
    if (recent.length < tries) return 0;
    final opens = recent[recent.length - tries] + window.inMilliseconds;
    return ((opens - _now().millisecondsSinceEpoch) / 60000).ceil();
  }

  Future<void> wrongPassword() async {
    final all = [..._recent(), _now().millisecondsSinceEpoch];
    _memory = all;
    await _box?.put(_key, all);
  }
}
