@TestOn('vm')
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:orning_and_evening_remembrances/core/sync/network/network_lookup_io.dart';

void main() {
  group('checkPlatformNetwork (LAN / self-hosted)', () {
    test('online when the backend answers, even without internet', () async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      final paths = <String>[];
      server.listen((req) {
        paths.add(req.uri.path);
        req.response
          ..statusCode = 401 // any HTTP answer proves reachability
          ..close();
      });
      addTearDown(() => server.close(force: true));

      final online = await checkPlatformNetwork(baseUrl: 'http://127.0.0.1:${server.port}');
      expect(online, isTrue);
      expect(paths, ['/auth/v1/health']);
    });

    test('offline when the backend port is closed', () async {
      final probe = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
      final port = probe.port;
      await probe.close();
      expect(await checkPlatformNetwork(baseUrl: 'http://127.0.0.1:$port'), isFalse);
    });

    test('offline when no backend URL is configured', () async {
      expect(await checkPlatformNetwork(baseUrl: ''), isFalse);
    });
  });
}
