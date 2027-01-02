import 'dart:convert';

import 'package:http/http.dart' as http;

import '../../core/config/supabase_config.dart';

/// The build number of this app. A test keeps it equal to the one in
/// pubspec.yaml, which also has to go up for every new release.
const int kAppBuild = 15;
const String kAppVersion = '1.8.0';

/// A newer app that the factory server offers for download.
class AppRelease {
  final int build;
  final String version;

  /// What the file must be when it has arrived. Not known from a server set up by an older update.
  final int? size;
  final String? sha256;

  const AppRelease(this.build, this.version, {this.size, this.sha256});

  /// What the server's version file says, or null when that is not newer.
  static AppRelease? newer(String body, {int than = kAppBuild}) {
    try {
      final map = jsonDecode(body);
      if (map is! Map) return null;
      final build = map['build'];
      if (build is! int || build <= than) return null;
      final size = map['size'], sha256 = map['sha256'];
      return AppRelease(
        build,
        '${map['version'] ?? ''}',
        size: size is int && size > 0 ? size : null,
        sha256: sha256 is String && RegExp(r'^[0-9a-fA-F]{64}$').hasMatch(sha256) ? sha256.toLowerCase() : null,
      );
    } on FormatException {
      return null; // no file there: the server answers with its web page
    }
  }

  static String get _base =>
      SupabaseConfig.projectUrl.replaceAll(RegExp(r'/+$'), '');

  Uri get download => Uri.parse('$_base/downloads/cmms-mobile.apk?v=$build');

  /// Asks the factory server, over its own network. Throws when it is not reachable.
  static Future<AppRelease?> fetch() async {
    if (!SupabaseConfig.isConfigured) return null;
    final answer = await http
        .get(Uri.parse('$_base/downloads/app-version.json'))
        .timeout(const Duration(seconds: 5));
    // A server in trouble is not "nothing newer".
    if (answer.statusCode >= 500) throw http.ClientException('status ${answer.statusCode}');
    return answer.statusCode == 200 ? newer(answer.body) : null;
  }
}
