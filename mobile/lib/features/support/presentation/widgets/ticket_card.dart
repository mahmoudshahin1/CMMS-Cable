import 'package:flutter/material.dart';
import '../../../../core/design/cmms_colors.dart';
import 'package:intl/intl.dart';

import '../../../../core/localization/app_strings.dart';
import '../../../../core/utils/bidi_text.dart';
import '../../../../core/widgets/c_kit.dart';
import '../../data/support_repository.dart';

class TicketCard extends StatelessWidget {
  final SupportTicket ticket;

  const TicketCard({super.key, required this.ticket});

  Color _statusColor(String status) {
    switch (status) {
      case 'open':
        return CmmsColors.light.brand;
      case 'in_review':
        return CmmsColors.light.info;
      case 'resolved':
        return CmmsColors.light.success;
      case 'closed':
      default:
        return CmmsColors.light.inkMuted;
    }
  }

  String _statusLabel(BuildContext context, String status) {
    switch (status) {
      case 'open':
        return context.tr('support_status_open');
      case 'in_review':
        return context.tr('support_status_in_review');
      case 'resolved':
        return context.tr('support_status_resolved');
      case 'closed':
        return context.tr('support_status_closed');
      default:
        return status;
    }
  }

  @override
  Widget build(BuildContext context) {
    final isComplaint = ticket.kind == 'complaint';
    final kindColor = isComplaint ? CmmsColors.light.danger : CmmsColors.light.brand;
    final kindLabel = isComplaint
        ? context.tr('support_kind_complaint')
        : context.tr('support_kind_message');
    final formattedDate = DateFormat('yyyy-MM-dd HH:mm').format(
      ticket.createdAt.toLocal(),
    );

    return CCard(
      margin: const EdgeInsets.only(bottom: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              CStatusPill(
                label: kindLabel,
                color: kindColor,
                icon: isComplaint
                    ? Icons.report_problem_rounded
                    : Icons.mail_outline_rounded,
              ),
              const SizedBox(width: 8),
              CStatusPill(
                label: _statusLabel(context, ticket.status),
                color: _statusColor(ticket.status),
              ),
              const Spacer(),
              Text(
                formattedDate,
                style: TextStyle(
                  color: cMutedColor(context),
                  fontSize: 11.5,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            ticket.subject,
            style: TextStyle(
              color: cTitleColor(context),
              fontSize: 15,
              fontWeight: FontWeight.w900,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            ticket.body,
            textDirection: textDirectionFor(ticket.body),
            style: TextStyle(
              color: cMutedColor(context),
              fontSize: 13.5,
              height: 1.45,
            ),
          ),
          if (ticket.adminReply != null &&
              ticket.adminReply!.trim().isNotEmpty) ...[
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: CmmsColors.light.success.withValues(alpha: 0.08),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(
                  color: CmmsColors.light.success.withValues(alpha: 0.25),
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(
                        Icons.verified_user_rounded,
                        size: 15,
                        color: CmmsColors.light.success,
                      ),
                      const SizedBox(width: 6),
                      Text(
                        context.tr('support_admin_reply'),
                        style: TextStyle(
                          color: CmmsColors.light.success,
                          fontSize: 12,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Text(
                    ticket.adminReply!,
                    textDirection: textDirectionFor(ticket.adminReply!),
                    style: TextStyle(
                      color: cTitleColor(context),
                      fontSize: 13,
                      height: 1.45,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}
