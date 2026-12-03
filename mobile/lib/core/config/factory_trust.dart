import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Trusts the factory server's private root CA for all Dart HTTP / WebSocket
/// traffic (Supabase auth, REST, storage, realtime).
///
/// The self-hosted server uses a certificate issued by the factory's own CA
/// (Caddy "internal" CA or the company CA). Android/iOS apps built with Flutter
/// do not trust user-installed CAs for Dart networking, so the CA is bundled:
/// put the PEM file at `assets/certs/factory_ca.pem` before building the
/// factory APK (see docs/deployment/DOCKER_DEPLOYMENT_GUIDE.md). When the file
/// is absent (cloud builds, tests) nothing changes.
class FactoryTrust {
  FactoryTrust._();

  static const String assetPath = 'assets/certs/factory_ca.pem';

  /// Returns true when a factory CA was loaded.
  static Future<bool> install() async {
    if (kIsWeb) return false; // browsers use the OS trust store
    try {
      final data = await rootBundle.load(assetPath);
      final bytes = data.buffer.asUint8List();
      if (bytes.isEmpty || !String.fromCharCodes(bytes).contains('BEGIN CERTIFICATE')) {
        return false;
      }
      SecurityContext.defaultContext.setTrustedCertificatesBytes(bytes);
      debugPrint('🔐 Factory CA trusted for backend connections');
      return true;
    } on FlutterError {
      return false; // asset not bundled
    } on TlsException catch (e) {
      // Already added (hot restart) or malformed file.
      debugPrint('⚠️ Factory CA not installed: ${e.message}');
      return false;
    } catch (e) {
      debugPrint('⚠️ Factory CA not installed: $e');
      return false;
    }
  }
}
