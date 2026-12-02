import 'package:flutter_test/flutter_test.dart';
import 'package:orning_and_evening_remembrances/features/work_orders/data/datasources/supabase_work_order_remote_data_source.dart';

void main() {
  group('isPermanentStorageRejection', () {
    test('permanent client rejections are not retried', () {
      for (final code in ['400', '403', '404', '409', '413', '415', '422']) {
        expect(isPermanentStorageRejection(code), isTrue, reason: code);
      }
    });

    test('auth expiry, timeout, rate limit and server errors are retried', () {
      for (final code in ['401', '408', '429', '500', '502', '503']) {
        expect(isPermanentStorageRejection(code), isFalse, reason: code);
      }
    });

    test('missing or non-numeric status is treated as transient', () {
      expect(isPermanentStorageRejection(null), isFalse);
      expect(isPermanentStorageRejection(''), isFalse);
      expect(isPermanentStorageRejection('Error'), isFalse);
    });
  });
}
