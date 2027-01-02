import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'user_directory_helper.dart';

class PersonName {
  final String name;

  /// The server's role code, or empty when it is not known.
  final String role;
  const PersonName(this.name, [this.role = '']);
}

/// Who is behind an id. The staff list is hidden from most people, so the
/// server answers for the asked ids only; answers are kept while the app runs.
class PeopleNames {
  PeopleNames._();
  static final PeopleNames instance = PeopleNames._();

  static final _uuid = RegExp(r'^[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}$', caseSensitive: false);
  static bool looksLikeId(String text) => _uuid.hasMatch(text.trim());

  static String unknown(bool isArabic) => isArabic ? 'مستخدم' : 'User';

  final Map<String, PersonName> _known = {};

  @visibleForTesting
  Future<List<dynamic>> Function(List<String> ids)? fetchForTest;

  Future<List<dynamic>> _fetch(List<String> ids) async =>
      await Supabase.instance.client.rpc('rpc_people_names', params: {'p_ids': ids}).timeout(const Duration(seconds: 8))
          as List;

  /// The names it could find; an id that is missing is unknown.
  Future<Map<String, PersonName>> lookup(Iterable<String?> ids) async {
    final asked = {for (final id in ids) if (id != null && id.trim().isNotEmpty) id.trim()};
    final missing = [for (final id in asked) if (!_known.containsKey(id) && looksLikeId(id)) id];
    if (missing.isNotEmpty) {
      try {
        // The server answers for five hundred at a time.
        for (var i = 0; i < missing.length; i += 500) {
          for (final row in await (fetchForTest ?? _fetch)(missing.skip(i).take(500).toList())) {
            final name = '${(row as Map)['full_name'] ?? ''}'.trim();
            if (name.isNotEmpty) _known['${row['id']}'] = PersonName(name, '${row['role'] ?? ''}'.toUpperCase());
          }
        }
      } catch (e) {
        debugPrint('PeopleNames: names did not load: $e');
      }
    }
    return {
      for (final id in asked)
        if (_known[id] ?? _onPhone(id) case final person?) id: person,
    };
  }

  /// Somebody this phone already met; used without a connection.
  static PersonName? _onPhone(String id) {
    final name = UserDirectoryHelper.resolveName(id);
    return name == null ? null : PersonName(name);
  }

  @visibleForTesting
  void clear() => _known.clear();
}

/// The role in words; empty when the code is not one of the built-in roles.
String roleCodeLabel(String code, bool isArabic) {
  final (ar, en) = switch (code.toUpperCase()) {
    'ADMIN' => ('مدير النظام', 'Admin'),
    'PLANT_MANAGER' => ('مدير المصنع', 'Plant manager'),
    'MAINTENANCE_SUPERVISOR' || 'SUPERVISOR' => ('مشرف صيانة', 'Maintenance supervisor'),
    'MAINTENANCE_ENGINEER' => ('مهندس صيانة', 'Maintenance engineer'),
    'PRODUCTION_SUPERVISOR' => ('مشرف إنتاج', 'Production supervisor'),
    'PRODUCTION_ENGINEER' => ('مهندس إنتاج', 'Production engineer'),
    'MAINTENANCE_TECH' || 'TECHNICIAN' => ('فني صيانة', 'Maintenance technician'),
    'OPERATOR' => ('مشغل', 'Operator'),
    'STOREKEEPER' => ('أمين مخزن', 'Storekeeper'),
    _ => ('', ''),
  };
  return isArabic ? ar : en;
}
