import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../../../core/auth/people_names.dart';
import '../../../../../core/auth/user_directory_helper.dart';
import '../../../domain/models/work_order_activity_log.dart';

/// Who did each step of an order, and the names behind the ids in its details.
class TimelinePeople {
  /// Event id to the id of who did it.
  final Map<String, String> actors;
  final Map<String, PersonName> names;
  const TimelinePeople({this.actors = const {}, this.names = const {}});

  static const _placeholders = {'', 'System User', 'System Automated', 'Operator Desk'};
  static const _idKeys = ['technicianId', 'technician_id', 'assignee_id', 'supervisorId', 'supervisor_id'];

  static Future<TimelinePeople> load(String? orderId, List<WorkOrderActivityLog> logs) async {
    final actors = {
      for (final log in logs)
        if (_actorInDetails(log) case final id?) log.id: id,
    };
    if (orderId != null && PeopleNames.looksLikeId(orderId)) {
      try {
        final rows = await Supabase.instance.client
            .from('work_order_events')
            .select('id, actor_id')
            .eq('work_order_id', orderId)
            .timeout(const Duration(seconds: 8));
        for (final row in rows) {
          if (row['actor_id'] != null) actors['${row['id']}'] = '${row['actor_id']}';
        }
      } catch (_) {
        // Without a connection the names written at the time are used.
      }
    }
    final names = await PeopleNames.instance.lookup([
      ...actors.values,
      for (final log in logs)
        for (final key in _idKeys)
          if (log.details?[key] case final String id) id,
    ]);
    return TimelinePeople(actors: actors, names: names);
  }

  static String? _actorInDetails(WorkOrderActivityLog log) {
    final id = log.details?['actor_id'] ?? log.details?['actorId'];
    return id is String && id.isNotEmpty ? id : null;
  }

  /// Never somebody else's name: when nobody knows, it says "User".
  PersonName actorOf(WorkOrderActivityLog log, {required bool isArabic}) {
    if (log.stepName == 'AUTO_CLOSED') return PersonName(isArabic ? 'النظام' : 'System');
    final id = actors[log.id] ?? _actorInDetails(log);
    if (names[id] case final person?) return person;
    final written = log.performedByName.trim();
    if (_placeholders.contains(written) || PeopleNames.looksLikeId(written)) {
      return PersonName(PeopleNames.unknown(isArabic));
    }
    return PersonName(written, log.performedByRole);
  }

  String nameOf(String value, {required bool isArabic}) =>
      names[value]?.name ??
      UserDirectoryHelper.resolveName(value) ??
      (PeopleNames.looksLikeId(value) ? PeopleNames.unknown(isArabic) : value);
}
