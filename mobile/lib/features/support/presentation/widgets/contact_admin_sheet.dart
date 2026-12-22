import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:uuid/uuid.dart';

import '../../../../core/config/support_config.dart';
import '../../../../core/design/app_typography.dart';
import '../../../../core/design/cmms_colors.dart';
import '../../../../core/design/components/components.dart';
import '../../../../core/design/tokens.dart';
import '../../../../core/errors/friendly_error.dart';
import '../../../../core/localization/app_strings.dart';
import '../../data/support_repository.dart';

/// Why the person writes; the admin sees it first.
enum ContactTopic { locked, password, other }

/// The message to the system admin from the sign-in page: it goes into the
/// app's inbox, with WhatsApp and e-mail beside it.
Future<void> showContactAdminSheet(
  BuildContext context, {
  SupportRepository? repository,
  ContactTopic topic = ContactTopic.other,
  String login = '',
}) {
  return showAppSheet<void>(
    context,
    title: context.isArabic ? 'رسالة لمدير النظام' : 'Message to the system admin',
    body: (_) => ContactAdminForm(repository: repository ?? SupportRepository(), topic: topic, login: login),
  );
}

class ContactAdminForm extends StatefulWidget {
  final SupportRepository repository;
  final ContactTopic topic;
  final String login;
  const ContactAdminForm({super.key, required this.repository, this.topic = ContactTopic.other, this.login = ''});

  @override
  State<ContactAdminForm> createState() => _ContactAdminFormState();
}

class _ContactAdminFormState extends State<ContactAdminForm> {
  final _id = const Uuid().v4();
  final _name = TextEditingController();
  late final _login = TextEditingController(text: widget.login);
  final _phone = TextEditingController();
  final _message = TextEditingController();
  ({String email, String whatsapp}) _contact = (email: SupportConfig.adminEmailFallback, whatsapp: '');
  bool _busy = false;
  bool _sent = false;
  bool _filled = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    widget.repository.fetchContact().then((c) {
      if (mounted) setState(() => _contact = c);
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_filled) return;
    _filled = true;
    final isAr = context.isArabic;
    _message.text = switch (widget.topic) {
      ContactTopic.locked => isAr ? 'حسابي اتقفل ومحتاج أفتحه.' : 'My account is locked and I need it opened.',
      ContactTopic.password => isAr ? 'نسيت كلمة السر ومحتاج واحدة جديدة.' : 'I forgot my password and need a new one.',
      ContactTopic.other => '',
    };
  }

  @override
  void dispose() {
    for (final c in [_name, _login, _phone, _message]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _send() async {
    final isAr = context.isArabic;
    if (_name.text.trim().length < 2 || _message.text.trim().length < 3) {
      setState(() => _error = isAr ? 'اكتب اسمك وطلبك' : 'Type your name and your request');
      return;
    }
    setState(() => (_busy = true, _error = null));
    try {
      await widget.repository.contactAdmin(
        id: _id,
        name: _name.text,
        login: _login.text,
        message: _message.text,
        phone: _phone.text,
        topic: widget.topic.name,
      );
      if (mounted) setState(() => _sent = true);
    } catch (e) {
      if (mounted) setState(() => _error = friendlyError(e, isAr));
    }
    if (mounted) setState(() => _busy = false);
  }

  String get _text => [
        if (_name.text.trim().isNotEmpty) _name.text.trim(),
        if (_login.text.trim().isNotEmpty) _login.text.trim(),
        _message.text.trim(),
      ].join('\n');

  Future<void> _launch(Uri uri) async {
    final opened = await launchUrl(uri, mode: LaunchMode.externalApplication);
    if (!opened && mounted) setState(() => _error = context.tr('support_email_launch_failed'));
  }

  @override
  Widget build(BuildContext context) {
    final isAr = context.isArabic;
    final colors = CmmsColors.of(context);
    if (_sent) {
      return Column(mainAxisSize: MainAxisSize.min, children: [
        IsoIcon(IsoIcons.check, tone: colors.success, size: 96),
        const SizedBox(height: AppSpace.xs),
        Text(isAr ? 'رسالتك وصلت لمدير النظام' : 'Your message reached the admin', style: AppText.title(context), textAlign: TextAlign.center),
        const SizedBox(height: AppSpace.md),
        AppButton.primary(label: isAr ? 'تمام' : 'Done', expanded: true, onPressed: () => Navigator.of(context).pop()),
      ]);
    }
    Widget field(String key, TextEditingController c, String label, {bool ltr = false, TextInputType? type, int lines = 1}) => Padding(
          padding: const EdgeInsets.only(bottom: AppSpace.sm),
          child: TextField(
            key: Key('contact_$key'),
            controller: c,
            keyboardType: type,
            textDirection: ltr ? TextDirection.ltr : null,
            minLines: lines,
            maxLines: lines == 1 ? 1 : 5,
            decoration: InputDecoration(labelText: label),
          ),
        );
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
      field('name', _name, isAr ? 'اسمك' : 'Your name'),
      field('login', _login, isAr ? 'كود الموظف أو الإيميل' : 'Employee code or e-mail', ltr: true),
      field('phone', _phone, isAr ? 'الموبايل (لو تحب)' : 'Phone (optional)', ltr: true, type: TextInputType.phone),
      field('message', _message, isAr ? 'طلبك' : 'Your request', lines: 3),
      if (_error != null)
        Padding(
          padding: const EdgeInsets.only(bottom: AppSpace.sm),
          child: Text(_error!, style: AppText.label(context, color: colors.danger)),
        ),
      AppButton.primary(
        key: const Key('contact_send'),
        label: isAr ? 'ابعت' : 'Send',
        icon: Icons.send_rounded,
        large: true,
        expanded: true,
        loading: _busy,
        onPressed: _busy ? null : _send,
      ),
      const SizedBox(height: AppSpace.xs),
      Row(mainAxisAlignment: MainAxisAlignment.center, children: [
        if (_contact.whatsapp.isNotEmpty)
          AppButton.text(
            label: isAr ? 'واتساب' : 'WhatsApp',
            icon: Icons.chat_rounded,
            onPressed: () => _launch(Uri.https('wa.me', '/${_contact.whatsapp}', {'text': _text})),
          ),
        AppButton.text(
          label: isAr ? 'إيميل' : 'E-mail',
          icon: Icons.email_outlined,
          onPressed: () => _launch(buildAdminMailto(_contact.email, note: _text)),
        ),
      ]),
    ]);
  }
}
