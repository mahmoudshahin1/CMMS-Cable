import 'dart:async';
import 'dart:io';

import '../../config/supabase_config.dart';
import 'server_clock.dart';

/// Native (Android/iOS/Desktop) connectivity check.
///
/// "Online" means the app can reach ITS OWN backend — not the public
/// internet. On the factory LAN the server is self-hosted and there may be no
/// internet at all, so probing a public host (previously `example.com`) made
/// the app believe it was offline forever and the outbox never synced.
///
/// Any HTTP response from `<SUPABASE_URL>/auth/v1/health` (even 401/404)
/// proves the server is reachable; DNS/TCP/TLS failures and timeouts do not.
Future<bool> checkPlatformNetwork({String? baseUrl}) async {
  final base = (baseUrl ?? SupabaseConfig.projectUrl).trim();
  if (base.isEmpty) return false;
  final uri = Uri.tryParse(
    '${base.endsWith('/') ? base : '$base/'}auth/v1/health',
  );
  if (uri == null || uri.host.isEmpty) return false;

  final client = HttpClient()..connectionTimeout = const Duration(seconds: 4);
  try {
    final request = await client.getUrl(uri).timeout(const Duration(seconds: 4));
    final apiKey = SupabaseConfig.publishableKey.trim();
    if (apiKey.isNotEmpty) request.headers.set('apikey', apiKey);
    final response =
        await request.close().timeout(const Duration(seconds: 4));
    await response.drain<void>().timeout(const Duration(seconds: 4));
    final date = response.headers.value(HttpHeaders.dateHeader);
    if (date != null) {
      try {
        ServerClock.heard(HttpDate.parse(date));
      } catch (_) {}
    }
    return response.statusCode > 0;
  } on SocketException catch (_) {
    return false;
  } on HandshakeException catch (_) {
    // Server reachable but its certificate is not trusted: sync would fail
    // anyway. See FactoryTrust (assets/certs/factory_ca.pem).
    return false;
  } on TimeoutException catch (_) {
    return false;
  } catch (_) {
    return false;
  } finally {
    client.close(force: true);
  }
}
