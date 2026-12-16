import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:orning_and_evening_remembrances/core/auth/idle_timeout_service.dart';
import 'package:orning_and_evening_remembrances/core/database/hive_boxes.dart';

void main() {
  late Directory tempDir;

  setUpAll(() async {
    tempDir = await Directory.systemTemp.createTemp('cmms_idle_test_');
    Hive.init(tempDir.path);
    await Hive.openBox(HiveBoxes.settingsBox);
  });

  tearDownAll(() async {
    await Hive.close();
    if (tempDir.existsSync()) {
      tempDir.deleteSync(recursive: true);
    }
  });

  setUp(() async {
    await Hive.box(HiveBoxes.settingsBox).clear();
    IdleTimeoutService.instance.resetForTest();
  });

  test('applies idle_timeout_minutes values including 0 (off) and fallback 60', () {
    final svc = IdleTimeoutService.instance;
    svc.applyRawValue('2');
    expect(svc.timeoutMinutes.value, 2);

    svc.applyRawValue('0');
    expect(svc.timeoutMinutes.value, 0);
    expect(svc.remainingSeconds(), isNull);
    expect(svc.isExpired(), isFalse);

    svc.applyRawValue('invalid');
    expect(svc.timeoutMinutes.value, 60);
  });

  test('computes expiry and 60-second warning window accurately', () {
    final svc = IdleTimeoutService.instance;
    final start = DateTime(2026, 12, 16, 10, 0, 0);
    svc.resetForTest(timeout: 2, lastInteraction: start);

    // 50 seconds elapsed -> 70s remaining (not in warning window yet)
    expect(svc.remainingSeconds(now: start.add(const Duration(seconds: 50))), 70);
    expect(svc.isExpired(now: start.add(const Duration(seconds: 50))), isFalse);

    // 75 seconds elapsed -> 45s remaining (inside 60s warning window)
    expect(svc.remainingSeconds(now: start.add(const Duration(seconds: 75))), 45);
    expect(svc.isExpired(now: start.add(const Duration(seconds: 75))), isFalse);

    // 120 seconds elapsed -> expired
    expect(svc.isExpired(now: start.add(const Duration(seconds: 120))), isTrue);
  });
}
