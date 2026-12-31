import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:uuid/uuid.dart';

import '../domain/field_facts.dart';

/// The field actions of an order. They need the server: they are decisions about now.
class FieldService {
  final SupabaseClient? _injected;
  const FieldService({SupabaseClient? client}) : _injected = client;
  static const _timeout = Duration(seconds: 12);
  static const _uuid = Uuid();

  SupabaseClient get _db => _injected ?? Supabase.instance.client;

  Future<void> _call(String name, Map<String, dynamic> params) => _db.rpc(name, params: params).timeout(_timeout);

  /// 1 to 99: the machine runs in part. Null: it stopped again.
  Future<void> setRunning(String workOrderId, int? percent, {String note = ''}) => _call('rpc_set_running', {
        'p_command_id': _uuid.v4(),
        'p_wo_id': workOrderId,
        'p_percent': percent,
        'p_note': note.trim().isEmpty ? null : note.trim(),
      });

  Future<void> hold(String workOrderId, int version, String reason, String note) => _call('rpc_set_pending_parts', {
        'p_command_id': _uuid.v4(),
        'p_wo_id': workOrderId,
        'p_expected_version': version,
        'p_note': note,
        'p_reason': reason,
      });

  /// The fault goes to the other trade as a new report; the stop keeps counting.
  Future<void> handOver(String workOrderId, String trade) => _call('rpc_transfer_order_trade', {
        'p_command_id': _uuid.v4(),
        'p_wo_id': workOrderId,
        'p_to': trade,
      });

  Future<void> setKind(String workOrderId, String kind) => _call('rpc_set_order_kind', {'p_wo_id': workOrderId, 'p_kind': kind});

  Future<void> setHelpers(String workOrderId, List<String> users) =>
      _call('rpc_set_order_helpers', {'p_wo_id': workOrderId, 'p_users': users});

  Future<List<String>> helpers(String workOrderId) async {
    final rows = await _db.from('work_order_helpers').select('user_id').eq('work_order_id', workOrderId).timeout(_timeout);
    return [for (final r in rows) r['user_id'] as String];
  }

  /// Free people first. Empty for whoever does not give out work.
  Future<List<TechnicianLoad>> technicians() async {
    final rows = await _db.rpc('rpc_technicians_load').timeout(_timeout);
    return [for (final r in rows as List) TechnicianLoad.fromRow(Map<String, dynamic>.from(r as Map))];
  }
}
