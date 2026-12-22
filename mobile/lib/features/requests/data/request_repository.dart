import 'dart:io';

import 'package:supabase_flutter/supabase_flutter.dart';

import '../domain/models/request_models.dart';

/// Reads and moves requests. Who sees and does what is decided by the server.
class RequestRepository {
  final SupabaseClient? _injected;
  const RequestRepository({SupabaseClient? client}) : _injected = client;
  static const _bucket = 'request-files';
  static const _timeout = Duration(seconds: 12);

  SupabaseClient get _db => _injected ?? Supabase.instance.client;
  Map<String, dynamic> _row(dynamic r) => Map<String, dynamic>.from(r as Map);

  Future<List<RequestFlow>> flows() async {
    final data = await _db
        .from('request_flows')
        .select('*, steps:request_flow_steps(*), units:request_units(*)')
        .order('sort', ascending: true)
        .timeout(_timeout);
    return [for (final r in data) RequestFlow.fromJson(_row(r))];
  }

  Future<RequestOverview> overview() async {
    final results = await Future.wait<dynamic>([
      flows(),
      _db.from('requests').select().order('created_at', ascending: false).limit(200),
      _db.rpc('rpc_requests_waiting_for_me'),
      _db.rpc('rpc_my_request_rights'),
    ]).timeout(_timeout);
    return RequestOverview(
      flows: results[0] as List<RequestFlow>,
      items: [for (final r in results[1] as List) RequestItem.fromJson(_row(r))],
      waitingForMe: {for (final id in results[2] as List) '$id'},
      sendable: {for (final r in results[3] as List) if ((r as Map)['can_send'] == true) '${r['flow_id']}'},
    );
  }

  Future<({RequestItem item, List<RequestEvent> events, List<String> files, bool mine})?> detail(String id) async {
    final results = await Future.wait<dynamic>([
      _db.from('requests').select().eq('id', id).maybeSingle(),
      _db.from('request_events').select().eq('request_id', id).order('id', ascending: true),
      _db.from('request_files').select('storage_path').eq('request_id', id).order('created_at', ascending: true),
      _db.rpc('rpc_requests_waiting_for_me'),
    ]).timeout(_timeout);
    if (results[0] == null) return null;
    final events = [for (final e in results[1] as List) _row(e)];
    final names = await _names({for (final e in events) '${e['actor_id']}'});
    return (
      item: RequestItem.fromJson(_row(results[0])),
      events: [
        for (final e in events)
          RequestEvent(
            action: '${e['action']}',
            stepName: '${e['step_name'] ?? ''}',
            note: '${e['note'] ?? ''}',
            actor: names['${e['actor_id']}'] ?? '',
            at: DateTime.parse('${e['created_at']}').toLocal(),
          ),
      ],
      files: [for (final f in results[2] as List) '${(f as Map)['storage_path']}'],
      mine: (results[3] as List).contains(id),
    );
  }

  Future<Map<String, String>> _names(Set<String> ids) async {
    if (ids.isEmpty) return const {};
    final rows = await _db.from('user_profiles').select('id, full_name').inFilter('id', ids.toList()).timeout(_timeout);
    return {for (final r in rows) '${r['id']}': '${r['full_name']}'};
  }

  /// [id] is made on the phone, so sending twice on a weak connection is still one request.
  Future<void> send({
    required String id,
    required String flowId,
    required String title,
    String description = '',
    String? department,
    String? machineId,
    String? unitId,
    bool urgent = false,
    Map<String, String> data = const {},
    List<String> photos = const [],
  }) async {
    await _db.rpc('rpc_request_create', params: {
      'p_id': id,
      'p_flow_id': flowId,
      'p_title': title.trim(),
      'p_description': description.trim(),
      'p_department': department,
      'p_machine_id': machineId,
      'p_unit_id': unitId,
      'p_urgent': urgent,
      'p_data': data,
    }).timeout(_timeout);
    for (final path in photos) {
      await addPhoto(id, path);
    }
  }

  Future<void> addPhoto(String id, String localPath) async {
    final ext = localPath.toLowerCase().endsWith('.png') ? 'png' : 'jpg';
    final path = '$id/${DateTime.now().microsecondsSinceEpoch}.$ext';
    await _db.storage.from(_bucket).upload(
          path,
          File(localPath),
          fileOptions: FileOptions(contentType: ext == 'png' ? 'image/png' : 'image/jpeg'),
        );
    await _db.rpc('rpc_request_add_file', params: {'p_id': id, 'p_path': path, 'p_name': ''});
  }

  Future<List<int>> file(String path) => _db.storage.from(_bucket).download(path);

  Future<void> act(
    RequestItem item,
    String action, {
    String note = '',
    String? route,
    Map<String, String> data = const {},
  }) =>
      _db.rpc('rpc_request_act', params: {
        'p_id': item.id,
        'p_action': action,
        'p_note': note.trim(),
        'p_step_id': action == 'comment' ? null : item.stepId,
        'p_route': route,
        'p_data': data,
      }).timeout(_timeout);
}
