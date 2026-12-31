import 'package:flutter_test/flutter_test.dart';
import 'package:orning_and_evening_remembrances/features/auth/data/device_login_guard.dart';

void main() {
  test('ten wrong passwords make this device wait, then it opens again', () async {
    var now = DateTime(2027, 1, 1, 8);
    final guard = DeviceLoginGuard(now: () => now);
    for (var i = 0; i < DeviceLoginGuard.tries - 1; i++) {
      await guard.wrongPassword();
    }
    expect(guard.minutesLeft, 0);
    await guard.wrongPassword();
    expect(guard.minutesLeft, 10);
    now = now.add(const Duration(minutes: 9, seconds: 30));
    expect(guard.minutesLeft, 1);
    now = now.add(const Duration(minutes: 1));
    expect(guard.minutesLeft, 0);
  });
}
