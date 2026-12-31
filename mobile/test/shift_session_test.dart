import 'package:flutter_test/flutter_test.dart';
import 'package:orning_and_evening_remembrances/core/auth/shift_session.dart';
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

  group('what ends a session', () {
    test('a network or server failure does not', () {
      expect(endsSession(AuthRetryableFetchException()), isFalse);
      expect(endsSession(Exception('SocketException')), isFalse);
      expect(endsSession(const AuthException('boom', statusCode: '500')), isFalse);
      expect(endsSession(const AuthException('slow down', statusCode: '429')), isFalse);
    });

    test('a refusal does', () {
      expect(endsSession(const AuthException('no', statusCode: '401')), isTrue);
      expect(endsSession(const AuthException('no', statusCode: '403')), isTrue);
      expect(endsSession(const AuthException('gone', statusCode: '400', code: 'refresh_token_not_found')), isTrue);
      expect(endsSession(AuthSessionMissingException()), isTrue);
    });
  });
}
