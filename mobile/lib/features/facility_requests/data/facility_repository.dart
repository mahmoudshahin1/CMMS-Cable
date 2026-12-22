import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:uuid/uuid.dart';

enum FacilityKind {
  forklift('forklift'),
  ac('ac');

  final String code;
  const FacilityKind(this.code);
}

class FacilityUnit {
  final String id;
  final FacilityKind kind;
  final String code;
  final String name;
  final String location;
  const FacilityUnit({required this.id, required this.kind, required this.code, required this.name, required this.location});

  factory FacilityUnit.fromJson(Map<String, dynamic> j) => FacilityUnit(
        id: j['id'].toString(),
        kind: j['kind'] == 'ac' ? FacilityKind.ac : FacilityKind.forklift,
        code: (j['code'] ?? '').toString(),
        name: (j['name'] ?? '').toString(),
        location: (j['location'] ?? '').toString(),
      );

  String get label => name.isEmpty ? code : '$code — $name';
}

class FacilityRequest {
  final String id;
  final FacilityKind kind;
  final String? unitId;
  final String locationText;
  final String description;
  final bool urgent;
  final String status; // open | in_progress | done
  final DateTime createdAt;
  const FacilityRequest({
    required this.id,
    required this.kind,
    required this.unitId,
    required this.locationText,
    required this.description,
    required this.urgent,
    required this.status,
    required this.createdAt,
  });

  factory FacilityRequest.fromJson(Map<String, dynamic> j) => FacilityRequest(
        id: j['id'].toString(),
        kind: j['kind'] == 'ac' ? FacilityKind.ac : FacilityKind.forklift,
        unitId: j['unit_id']?.toString(),
        locationText: (j['location_text'] ?? '').toString(),
        description: (j['description'] ?? '').toString(),
        urgent: j['urgent'] == true,
        status: (j['status'] ?? 'open').toString(),
        createdAt: DateTime.tryParse((j['created_at'] ?? '').toString()) ?? DateTime.now(),
      );
}

/// Forklift / air-conditioning requests (not tied to production machines).
class FacilityRepository {
  final SupabaseClient _client;
  final Uuid _uuid;
  FacilityRepository({SupabaseClient? client, Uuid? uuid})
      : _client = client ?? Supabase.instance.client,
        _uuid = uuid ?? const Uuid();

  Future<List<FacilityUnit>> units(FacilityKind kind) async {
    final data = await _client.from('facility_units').select().eq('kind', kind.code).eq('is_active', true).order('code');
    return (data as List).map((e) => FacilityUnit.fromJson(Map<String, dynamic>.from(e as Map))).toList();
  }

  Future<List<FacilityRequest>> requests(FacilityKind kind) async {
    final data = await _client
        .from('facility_requests')
        .select()
        .eq('kind', kind.code)
        .order('created_at', ascending: false)
        .limit(50);
    return (data as List).map((e) => FacilityRequest.fromJson(Map<String, dynamic>.from(e as Map))).toList();
  }

  Future<void> create({
    required FacilityKind kind,
    String? unitId,
    String location = '',
    String description = '',
    bool urgent = false,
    String? commandId,
  }) async {
    await _client.rpc('rpc_create_facility_request', params: {
      'p_command_id': commandId ?? _uuid.v4(),
      'p_kind': kind.code,
      'p_unit_id': unitId,
      'p_location_text': location.trim(),
      'p_description': description.trim(),
      'p_urgent': urgent,
    });
  }

  Future<void> setStatus(String id, String status) async {
    await _client.rpc('rpc_set_facility_request_status', params: {'p_id': id, 'p_status': status, 'p_note': ''});
  }
}
