import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:orning_and_evening_remembrances/core/auth/shift_session.dart';
import 'package:orning_and_evening_remembrances/core/config/app_config.dart';
import 'package:orning_and_evening_remembrances/core/database/hive_boxes.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
  const starts = ShiftSession.defaultStarts; // 07:30, 15:30, 23:30
  DateTime at(int day, int hour, [int minute = 0]) => DateTime(2027, 1, day, hour, minute);

  group('end of shift', () {
    test('is the next shift change after signing in', () {
      expect(ShiftSession.endOfShift(at(4, 8), starts), at(4, 15, 30));
      expect(ShiftSession.endOfShift(at(4, 16), starts), at(4, 23, 30));
    });

    test('crosses midnight for the night shift', () {
      expect(ShiftSession.endOfShift(at(4, 23, 45), starts), at(5, 7, 30));
      expect(ShiftSession.endOfShift(at(5, 2), starts), at(5, 7, 30));
    });

    test('arriving shortly before a change counts for the shift that starts', () {
      expect(ShiftSession.endOfShift(at(4, 7, 10), starts), at(4, 15, 30));
      expect(ShiftSession.endOfShift(at(4, 23, 5), starts), at(5, 7, 30));
    });

    test('earlier than that still ends at the coming change', () {
      expect(ShiftSession.endOfShift(at(4, 6, 45), starts), at(4, 7, 30));
    });

    test('follows the times the admin set, in any order', () {
      expect(ShiftSession.endOfShift(at(4, 9), [22 * 60, 6 * 60, 14 * 60]), at(4, 14));
    });
  });

  group('a stored session', () {
    late Directory dir;
    final session = ShiftSession.instance;

    setUpAll(() async {
      dir = await Directory.systemTemp.createTemp('cmms_shift_test_');
      Hive.init(dir.path);
      await Hive.openBox(HiveBoxes.settingsBox);
    });
    tearDownAll(() async {
      await Hive.close();
      if (dir.existsSync()) dir.deleteSync(recursive: true);
    });
    setUp(() async {
      AppConfig.instance.setForTest(null);
      await session.end();
      await Hive.box(HiveBoxes.settingsBox).clear();
    });

    test('is over at the shift change and not before', () async {
      await session.begin(at(4, 8));
      expect(session.isOver(now: at(4, 15, 29)), isFalse);
      expect(session.isOver(now: at(4, 15, 30)), isTrue);
    });

    test('new shift times never end it in the past', () async {
      await session.begin(at(4, 7, 20));
      expect(session.endsAt(now: at(4, 7, 20)), at(4, 15, 30));
      AppConfig.instance.setForTest({
        'settings': {'shifts': '{"shift1":"08:00","shift2":"16:00","shift3":"00:00"}'},
      });
      expect(session.endsAt(now: at(4, 10)), at(4, 16));
      expect(session.isOver(now: at(4, 10)), isFalse);
    });

    test('nobody signed in means nothing to end', () {
      expect(session.endsAt(), isNull);
      expect(session.isOver(), isFalse);
    });
  });

  group('what ends a session', () {
    test('a network or server failure does not', () {
      expect(endsSession(AuthRetryableFetchException()), isFalse);
      expect(endsSession(Exception('SocketException')), isFalse);
      expect(endsSession(const AuthException('boom', statusCode: '500')), isFalse);
      expect(endsSession(const AuthException('slow down', statusCode: '429')), isFalse);
      expect(endsSession(const AuthException('no route', statusCode: '404')), isFalse);
    });

    test('a refusal does', () {
      expect(endsSession(const AuthException('no', statusCode: '403', code: 'session_not_found')), isTrue);
      expect(endsSession(const AuthException('no', statusCode: '403', code: 'user_banned')), isTrue);
      expect(endsSession(const AuthException('gone', statusCode: '400', code: 'refresh_token_not_found')), isTrue);
      expect(endsSession(AuthSessionMissingException()), isTrue);
    });
  });
}
