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

  Future<String> fetchAdminEmail() async => (await fetchContact()).email;

  /// The admin's e-mail and WhatsApp number, as far as they are set.
  Future<({String email, String whatsapp})> fetchContact() async {
    try {
      final rows = await _client!.from('app_settings').select('key, value').inFilter('key', ['admin_contact_email', 'admin_whatsapp']);
      final values = {for (final r in rows) '${r['key']}': '${r['value'] ?? ''}'.trim()};
      final email = values['admin_contact_email'] ?? '';
      return (
        email: email.isEmpty ? SupportConfig.adminEmailFallback : email,
        whatsapp: (values['admin_whatsapp'] ?? '').replaceAll(RegExp(r'[^0-9]'), ''),
      );
    } catch (_) {
      return (email: SupportConfig.adminEmailFallback, whatsapp: '');
    }
  }

  /// A message from someone who cannot sign in. [id] is made once, so pressing twice sends one.
  Future<void> contactAdmin({
    required String id,
    required String name,
    required String login,
    required String message,
    required String phone,
    required String topic,
  }) async {
    final client = _client;
    if (client == null) throw StateError('Supabase client unavailable');
    await client.rpc('rpc_contact_admin', params: {
      'p_id': id,
      'p_name': name.trim(),
      'p_login': login.trim(),
      'p_message': message.trim(),
      'p_phone': phone.trim(),
      'p_topic': topic,
    }).timeout(const Duration(seconds: 12));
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
