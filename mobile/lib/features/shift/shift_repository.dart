import 'package:supabase_flutter/supabase_flutter.dart';

typedef ShiftOrder = ({String id, String code, String title, String machine, String? reason, int? percent, DateTime since, bool outside, String note});
typedef ShiftPerson = ({String name, String specialty, int finished, int orders, String workingOn});
typedef ShiftNote = ({String id, String body, String author, DateTime at, String? orderCode});

class ShiftSummary {
  final String day;
  final String shift;
  final DateTime from;
  final DateTime to;
  final bool isNow;
  final int? crew;
  final int worked;
  final int opened;
  final int finished;
  final int stoppedNow;
  final int outsideMinutes;
  final int insideMinutes;
  final List<ShiftOrder> waiting;
  final List<ShiftOrder> partial;
  final List<ShiftPerson> people;

  ShiftSummary.fromJson(Map<String, dynamic> j)
      : day = j['day'] as String,
        shift = j['shift'] as String,
        from = DateTime.parse(j['from'] as String),
        to = DateTime.parse(j['to'] as String),
        isNow = j['now'] == true,
        crew = (j['crew'] as num?)?.toInt(),
        worked = _int(j['worked']),
        opened = _int(j['opened']),
        finished = _int(j['finished']),
        stoppedNow = _int(j['stopped_now']),
        outsideMinutes = _int(j['outside_minutes']),
        insideMinutes = _int(j['inside_minutes']),
        waiting = [for (final o in j['waiting'] as List? ?? const []) _order(o as Map)],
        partial = [for (final o in j['partial'] as List? ?? const []) _order(o as Map)],
        people = [
          for (final p in j['people'] as List? ?? const [])
            (
              name: '${(p as Map)['name'] ?? ''}',
              specialty: '${p['specialty'] ?? ''}',
              finished: _int(p['finished']),
              orders: _int(p['orders']),
              workingOn: '${p['working_on'] ?? ''}',
            ),
        ];

  static int _int(Object? v) => (v as num?)?.toInt() ?? 0;
  static ShiftOrder _order(Map o) => (
        id: o['id'] as String,
        code: '${o['code'] ?? ''}',
        title: '${o['title'] ?? ''}',
        machine: '${o['machine'] ?? ''}',
        reason: o['reason'] as String?,
        percent: (o['percent'] as num?)?.toInt(),
        since: DateTime.tryParse('${o['since']}') ?? DateTime.now(),
        outside: o['outside'] == true,
        note: '${o['note'] ?? ''}',
      );

  /// What the lead wrote, or who the system saw.
  int get technicians => crew ?? worked;
}

/// The shift before or after; the third shift belongs to the day it started in.
({String day, String shift}) shiftStep(String day, String shift, {required bool forward}) {
  const names = ['shift1', 'shift2', 'shift3'];
  final next = names.indexOf(shift) + (forward ? 1 : -1);
  if (next >= 0 && next < 3) return (day: day, shift: names[next]);
  final d = DateTime.parse('${day}T12:00:00Z').add(Duration(days: forward ? 1 : -1));
  return (day: d.toIso8601String().substring(0, 10), shift: forward ? 'shift1' : 'shift3');
}

class ShiftRepository {
  final SupabaseClient? _injected;
  const ShiftRepository({SupabaseClient? client}) : _injected = client;
  static const _timeout = Duration(seconds: 12);

  SupabaseClient get _db => _injected ?? Supabase.instance.client;

  Future<ShiftSummary> summary({String? day, String? shift, String? factory}) async => ShiftSummary.fromJson(
        Map<String, dynamic>.from(await _db
            .rpc('rpc_shift_summary', params: {'p_day': day, 'p_shift': shift, 'p_factory': factory}).timeout(_timeout) as Map),
      );

  Future<List<ShiftNote>> notes(String day, String shift, String? factory) async {
    var query = _db.from('shift_notes').select('id, body, author, created_at, order:work_orders(code)').eq('day', day).eq('shift', shift);
    if (factory != null) query = query.eq('factory_code', factory);
    final rows = await query.order('created_at', ascending: false).timeout(_timeout);
    final authors = {for (final r in rows) r['author'] as String}.toList();
    final names = <String, String>{};
    if (authors.isNotEmpty) {
      final people = await _db.rpc('rpc_people_names', params: {'p_ids': authors}).timeout(_timeout);
      for (final p in people as List) {
        names['${(p as Map)['id']}'] = '${p['full_name'] ?? ''}';
      }
    }
    return [
      for (final r in rows)
        (
          id: r['id'] as String,
          body: r['body'] as String,
          author: names[r['author']] ?? '',
          at: DateTime.parse(r['created_at'] as String),
          orderCode: (r['order'] as Map?)?['code'] as String?,
        ),
    ];
  }

  Future<void> saveCrew(ShiftSummary s, String factory, int technicians) => _db.from('shift_crew').upsert({
        'day': s.day,
        'shift': s.shift,
        'factory_code': factory,
        'technicians': technicians,
        'saved_by': _db.auth.currentUser?.id,
        'saved_at': DateTime.now().toUtc().toIso8601String(),
      }).timeout(_timeout);

  /// The server writes the day and the shift itself.
  Future<void> addNote(ShiftSummary s, String factory, String body) => _db
      .from('shift_notes')
      .insert({'factory_code': factory, 'body': body.trim(), 'day': s.day, 'shift': s.shift}).timeout(_timeout);
}
