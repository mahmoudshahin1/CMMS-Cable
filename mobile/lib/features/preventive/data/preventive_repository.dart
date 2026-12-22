import 'package:supabase_flutter/supabase_flutter.dart';

import '../domain/preventive_models.dart';

/// Reads the preventive dates and moves one of them. Orders make themselves on the server.
class PreventiveRepository {
  final SupabaseClient? _injected;
  const PreventiveRepository({SupabaseClient? client}) : _injected = client;
  static const _timeout = Duration(seconds: 12);

  SupabaseClient get _db => _injected ?? Supabase.instance.client;

  Future<PmBoard> board() async =>
      PmBoard.fromJson(Map<String, dynamic>.from(await _db.rpc('rpc_pm_board').timeout(_timeout) as Map));

  Future<void> move(PmLine line, DateTime day, String reason) => _db.rpc('rpc_pm_move', params: {
        'p_id': line.planId,
        'p_machine_id': line.machineId,
        'p_date': day.toIso8601String().substring(0, 10),
        'p_reason': reason.trim(),
      }).timeout(_timeout);

  Future<void> orderNow(PmLine line) =>
      _db.rpc('rpc_pm_order_now', params: {'p_id': line.planId, 'p_machine_id': line.machineId}).timeout(_timeout);
}
