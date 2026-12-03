import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/config/support_config.dart';

class SupportTicket {
  final String id;
  final String kind;
  final String? category;
  final String subject;
  final String body;
  final String status;
  final String createdBy;
  final DateTime createdAt;
  final DateTime updatedAt;
  final String? adminReply;
  final String? repliedBy;
  final DateTime? repliedAt;

  const SupportTicket({
    required this.id,
    required this.kind,
    this.category,
    required this.subject,
    required this.body,
    required this.status,
    required this.createdBy,
    required this.createdAt,
    required this.updatedAt,
    this.adminReply,
    this.repliedBy,
    this.repliedAt,
  });

  factory SupportTicket.fromJson(Map<String, dynamic> json) {
    return SupportTicket(
      id: json['id'] as String,
      kind: json['kind'] as String? ?? 'message',
      category: json['category'] as String?,
      subject: json['subject'] as String? ?? '',
      body: json['body'] as String? ?? '',
      status: json['status'] as String? ?? 'open',
      createdBy: json['created_by'] as String? ?? '',
      createdAt:
          DateTime.tryParse(json['created_at'] as String? ?? '') ??
          DateTime.now(),
      updatedAt:
          DateTime.tryParse(json['updated_at'] as String? ?? '') ??
          DateTime.now(),
      adminReply: json['admin_reply'] as String?,
      repliedBy: json['replied_by'] as String?,
      repliedAt: json['replied_at'] != null
          ? DateTime.tryParse(json['replied_at'] as String)
          : null,
    );
  }
}

class SupportRepository {
  final SupabaseClient? _injectedClient;

  SupportRepository({SupabaseClient? client}) : _injectedClient = client;

  SupabaseClient? get _client {
    if (_injectedClient != null) return _injectedClient;
    try {
      return Supabase.instance.client;
    } catch (_) {
      return null;
    }
  }

  Future<String> fetchAdminEmail() async {
    final client = _client;
    if (client == null) return SupportConfig.adminEmailFallback;
    try {
      final row = await client
          .from('app_settings')
          .select('value')
          .eq('key', 'admin_contact_email')
          .maybeSingle();
      final value = (row?['value'] as String?)?.trim();
      if (value != null && value.isNotEmpty) {
        return value;
      }
      return SupportConfig.adminEmailFallback;
    } catch (_) {
      return SupportConfig.adminEmailFallback;
    }
  }

  Future<List<SupportTicket>> myTickets() async {
    final client = _client;
    if (client == null) {
      throw StateError('Supabase client unavailable');
    }
    final rows = await client
        .from('support_tickets')
        .select()
        .order('created_at', ascending: false);
    return (rows as List<dynamic>)
        .map((e) => SupportTicket.fromJson(Map<String, dynamic>.from(e as Map)))
        .toList();
  }

  Future<void> submit({
    required String kind,
    String? category,
    required String subject,
    required String body,
  }) async {
    final client = _client;
    if (client == null) {
      throw StateError('Supabase client unavailable');
    }
    await client.from('support_tickets').insert({
      'kind': kind,
      if (kind == 'complaint' && category != null) 'category': category,
      'subject': subject.trim(),
      'body': body.trim(),
    });
  }
}
