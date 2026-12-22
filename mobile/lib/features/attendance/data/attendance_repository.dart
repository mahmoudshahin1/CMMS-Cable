import 'package:supabase_flutter/supabase_flutter.dart';

import '../domain/attendance_month.dart';

/// Reads and records attendance; the server limits each person to their departments.
class AttendanceRepository {
  final SupabaseClient? _injected;
  const AttendanceRepository({SupabaseClient? client}) : _injected = client;
  static const _timeout = Duration(seconds: 12);

  SupabaseClient get _db => _injected ?? Supabase.instance.client;

  Future<List<Employee>> employees() async {
    final rows = await _db
        .from('employees')
        .select('id, code, name, department')
        .eq('is_active', true)
        .order('code', ascending: true)
        .limit(1000)
        .timeout(_timeout);
    return [
      for (final r in rows)
        Employee(id: '${r['id']}', code: '${r['code']}', name: '${r['name']}', department: '${r['department']}'),
    ];
  }

  /// Marks by worker, then by day.
  Future<Map<String, Map<String, DayMark>>> marks(List<String> employeeIds, DateTime from, DateTime to) async {
    final out = <String, Map<String, DayMark>>{};
    // The server returns at most 1000 rows at a time.
    for (var i = 0; i < employeeIds.length; i += 25) {
      final rows = await _db
          .from('attendance_days')
          .select('employee_id, day, kind, overtime_hours, note')
          .inFilter('employee_id', employeeIds.skip(i).take(25).toList())
          .gte('day', dayKey(from))
          .lte('day', dayKey(to))
          .timeout(_timeout);
      for (final r in rows) {
        (out['${r['employee_id']}'] ??= {})['${r['day']}'] = DayMark(
          kind: '${r['kind'] ?? ''}',
          overtime: (r['overtime_hours'] as num?)?.toDouble() ?? 0,
          note: '${r['note'] ?? ''}',
        );
      }
    }
    return out;
  }

  Future<void> save(DateTime day, Map<String, DayMark> byEmployee) => _db.rpc('rpc_attendance_save', params: {
        'p_rows': [
          for (final e in byEmployee.entries)
            {
              'employee_id': e.key,
              'day': dayKey(day),
              'kind': e.value.kind,
              'overtime_hours': e.value.overtime,
              'note': e.value.note,
            },
        ],
      }).timeout(_timeout);
}
