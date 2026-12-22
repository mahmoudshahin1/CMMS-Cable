import 'package:hive/hive.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../domain/models/catalog_part.dart';

typedef FetchPartsRemote = Future<List<Map<String, dynamic>>> Function();
typedef FetchBomRemote = Future<List<String>> Function(String machineId);
typedef ReturnPartRemote = Future<void> Function(String orderPartId, double quantity);

class SparePartsCatalogRepository {
  static const String boxName = 'spare_parts_catalog';
  static const String _partsKey = 'parts';

  final FetchPartsRemote? _fetchPartsRemote;
  final FetchBomRemote? _fetchBomRemote;
  final ReturnPartRemote? _returnPartRemote;

  SparePartsCatalogRepository({
    FetchPartsRemote? fetchPartsRemote,
    FetchBomRemote? fetchBomRemote,
    ReturnPartRemote? returnPartRemote,
  }) : _fetchPartsRemote = fetchPartsRemote,
       _fetchBomRemote = fetchBomRemote,
       _returnPartRemote = returnPartRemote;

  Future<Box<dynamic>> _openBox() async {
    if (Hive.isBoxOpen(boxName)) {
      return Hive.box<dynamic>(boxName);
    }
    return Hive.openBox<dynamic>(boxName);
  }

  Future<List<CatalogPart>> _readCachedParts() async {
    final box = await _openBox();
    final raw = box.get(_partsKey);
    if (raw is! List) return const [];
    return raw
        .whereType<Map>()
        .map((m) => CatalogPart.fromJson(Map<String, dynamic>.from(m)))
        .toList();
  }

  Future<void> _writeCachedParts(List<CatalogPart> parts) async {
    final box = await _openBox();
    await box.put(_partsKey, parts.map((p) => p.toJson()).toList());
  }

  Future<List<Map<String, dynamic>>> _defaultFetchParts() async {
    final rows = await Supabase.instance.client
        .from('spare_parts')
        .select('id, part_code, name, unit, quantity_on_hand, reorder_level, unit_cost, location, is_active')
        .eq('is_active', true)
        .order('name');
    return (rows as List<dynamic>)
        .map((e) => Map<String, dynamic>.from(e as Map))
        .toList();
  }

  Future<List<String>> _defaultFetchBom(String machineId) async {
    final rows = await Supabase.instance.client
        .from('machine_bom')
        .select('spare_part_id')
        .eq('machine_id', machineId);
    return (rows as List<dynamic>)
        .map((e) => (e as Map)['spare_part_id']?.toString() ?? '')
        .where((id) => id.isNotEmpty)
        .toList();
  }

  Future<List<CatalogPart>> getAll({bool refresh = false}) async {
    final cached = await _readCachedParts();
    if (!refresh && cached.isNotEmpty) {
      return cached;
    }
    try {
      final rows = await (_fetchPartsRemote ?? _defaultFetchParts)();
      final parts =
          rows.map(CatalogPart.fromJson).where((p) => p.isActive).toList();
      await _writeCachedParts(parts);
      return parts;
    } catch (_) {
      return cached;
    }
  }

  Future<List<String>> bomPartIdsForMachine(String machineId) async {
    final box = await _openBox();
    final key = 'bom_$machineId';
    final cachedRaw = box.get(key);
    final cached = cachedRaw is List
        ? cachedRaw.map((e) => e.toString()).toList()
        : const <String>[];
    try {
      final ids = await (_fetchBomRemote ?? _defaultFetchBom)(machineId);
      await box.put(key, ids);
      return ids;
    } catch (_) {
      return cached;
    }
  }

  /// Gives back what was taken for an order and not used. Needs the server.
  Future<void> returnPart(String orderPartId, double quantity) =>
      (_returnPartRemote ?? _defaultReturnPart)(orderPartId, quantity);

  Future<void> _defaultReturnPart(String orderPartId, double quantity) =>
      Supabase.instance.client.rpc('rpc_return_order_part', params: {
        'p_order_part_id': orderPartId,
        'p_quantity': quantity,
        'p_note': '',
      }).timeout(const Duration(seconds: 10));

  List<CatalogPart> search(
    List<CatalogPart> all,
    String q, {
    Set<String> bomPartIds = const {},
  }) {
    final needle = _normalize(q);
    final matches = needle.isEmpty
        ? List<CatalogPart>.from(all)
        : all.where((p) {
            return _normalize(p.code).contains(needle) ||
                _normalize(p.name).contains(needle);
          }).toList();

    matches.sort((a, b) {
      final aBom = bomPartIds.contains(a.id) ? 0 : 1;
      final bBom = bomPartIds.contains(b.id) ? 0 : 1;
      if (aBom != bBom) return aBom.compareTo(bBom);
      return a.name.compareTo(b.name);
    });
    return matches;
  }

  static String _normalize(String input) {
    return input
        .trim()
        .toLowerCase()
        .replaceAll(RegExp(r'[\u064B-\u065F\u0670]'), '')
        .replaceAll('أ', 'ا')
        .replaceAll('إ', 'ا')
        .replaceAll('آ', 'ا')
        .replaceAll('ة', 'ه')
        .replaceAll('ى', 'ي');
  }
}
