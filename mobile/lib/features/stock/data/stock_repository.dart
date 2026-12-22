import 'package:supabase_flutter/supabase_flutter.dart';

class StockPart {
  final String code;
  final String name;
  final String location;
  final double onHand;
  final bool low;
  const StockPart({required this.code, required this.name, required this.location, required this.onHand, required this.low});

  bool get out => onHand <= 0;
}

/// What is on the shelves. Receiving and counting are done on the web page.
class StockRepository {
  final SupabaseClient? _injected;
  const StockRepository({SupabaseClient? client}) : _injected = client;

  Future<List<StockPart>> parts() async {
    final rows = await (_injected ?? Supabase.instance.client)
        .from('spare_parts')
        .select('part_code, name, location, quantity_on_hand, low_since')
        .eq('is_active', true)
        .order('name')
        .timeout(const Duration(seconds: 12));
    return [
      for (final r in rows)
        StockPart(
          code: '${r['part_code']}',
          name: '${r['name']}',
          location: '${r['location'] ?? ''}',
          onHand: (r['quantity_on_hand'] as num? ?? 0).toDouble(),
          low: r['low_since'] != null || (r['quantity_on_hand'] as num? ?? 0) <= 0,
        ),
    ];
  }
}
