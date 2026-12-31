import 'dart:convert';

import 'package:http/http.dart' as http;

import '../../core/config/supabase_config.dart';

/// The build number of this app. A test keeps it equal to the one in
/// pubspec.yaml, which also has to go up for every new release.
const int kAppBuild = 13;

/// A newer app that the factory server offers for download.
class AppRelease {
  final int build;
  final String version;

  const AppRelease(this.build, this.version);

  /// What the server's version file says, or null when that is not newer.
  static AppRelease? newer(String body, {int than = kAppBuild}) {
    try {
      final map = jsonDecode(body);
      if (map is! Map) return null;
      final build = map['build'];
      if (build is! int || build <= than) return null;
      return AppRelease(build, '${map['version'] ?? ''}');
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
    return answer.statusCode == 200 ? newer(answer.body) : null;
  }
}
