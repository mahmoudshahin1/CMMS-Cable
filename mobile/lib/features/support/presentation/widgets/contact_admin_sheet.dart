import 'package:flutter/material.dart';
import '../../../../core/design/cmms_colors.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../../core/config/support_config.dart';
import '../../../../core/localization/app_strings.dart';
import '../../../../core/widgets/c_kit.dart';
import '../../data/support_repository.dart';

/// Shows the "Contact System Admin" bottom sheet with the admin email,
/// a mailto launch button, and a copy button.
Future<void> showContactAdminSheet(
  BuildContext context, {
  SupportRepository? repository,
  String? userName,
  String? titleOverride,
  String? bodyOverride,
  String? note,
}) {
  return showCSheet<void>(
    context: context,
    builder: (ctx) => ContactAdminSheetContent(
      repository: repository ?? SupportRepository(),
      userName: userName,
      titleOverride: titleOverride,
      bodyOverride: bodyOverride,
      note: note,
    ),
  );
}

class ContactAdminSheetContent extends StatefulWidget {
  final SupportRepository repository;
  final String? userName;
  final String? titleOverride;
  final String? bodyOverride;

  /// What the message to the admin already says.
  final String? note;

  const ContactAdminSheetContent({
    super.key,
    required this.repository,
    this.userName,
    this.titleOverride,
    this.bodyOverride,
    this.note,
  });

  @override
  State<ContactAdminSheetContent> createState() =>
      _ContactAdminSheetContentState();
}

class _ContactAdminSheetContentState extends State<ContactAdminSheetContent> {
  String _email = SupportConfig.adminEmailFallback;

  @override
  void initState() {
    super.initState();
    _loadEmail();
  }

  Future<void> _loadEmail() async {
    final fetched = await widget.repository.fetchAdminEmail();
    if (!mounted) return;
    if (fetched != _email) {
      setState(() => _email = fetched);
    }
  }

  Future<void> _sendEmail() async {
    final uri = buildAdminMailto(_email, userName: widget.userName, note: widget.note);
    final launched = await launchUrl(
      uri,
      mode: LaunchMode.externalApplication,
    );
    if (!launched && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(context.tr('support_email_launch_failed'))),
      );
    }
  }

  Future<void> _copyEmail() async {
    await Clipboard.setData(ClipboardData(text: _email));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(context.tr('support_email_copied'))),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            CIconTile(
              icon: Icons.support_agent_rounded,
              color: CmmsColors.of(context).brand,
              size: 48,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                widget.titleOverride ?? context.tr('support_contact_title'),
                style: TextStyle(
                  color: cTitleColor(context),
                  fontSize: 17,
                  fontWeight: FontWeight.w900,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        Text(
          widget.bodyOverride ?? context.tr('support_contact_subtitle'),
          style: TextStyle(
            color: cMutedColor(context),
            fontSize: 13.5,
            height: 1.5,
          ),
        ),
        const SizedBox(height: 14),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          decoration: BoxDecoration(
            color: cFieldColor(context),
            borderRadius: BorderRadius.circular(14),
          ),
          child: Row(
            children: [
              Icon(Icons.email_outlined, color: CmmsColors.of(context).brand, size: 20),
              const SizedBox(width: 10),
              Expanded(
                child: SelectableText(
                  _email,
                  style: TextStyle(
                    color: cTitleColor(context),
                    fontSize: 14,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        CGradientButton(
          label: context.tr('support_send_email'),
          icon: Icons.send_rounded,
          onPressed: _sendEmail,
        ),
        const SizedBox(height: 10),
        CSoftButton(
          label: context.tr('support_copy_email'),
          icon: Icons.copy_rounded,
          onPressed: _copyEmail,
        ),
      ],
    );
  }
}
