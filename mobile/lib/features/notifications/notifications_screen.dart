import 'package:flutter/material.dart';

import '../../core/design/app_typography.dart';
import '../../core/design/cmms_colors.dart';
import '../../core/design/components/screen_header.dart';
import '../../core/design/tokens.dart';
import '../../core/localization/app_strings.dart';
import 'notification_center.dart';
import 'open_order.dart';

class NotificationsScreen extends StatelessWidget {
  final NotificationCenter? center;

  const NotificationsScreen({super.key, this.center});

  @override
  Widget build(BuildContext context) {
    final source = center ?? NotificationCenter.instance;
    final isAr = context.isArabic;
    final colors = CmmsColors.of(context);
    return Scaffold(
      body: ListenableBuilder(
        listenable: source,
        builder: (context, _) => Column(
          children: [
            ScreenHeader.compact(
              title: isAr ? 'الإشعارات' : 'Notifications',
              showBell: false,
              actions: [
                if (source.unread > 0)
                  IconButton(
                    key: const Key('notifications_read_all'),
                    tooltip: isAr ? 'اتقرا كله' : 'Mark all read',
                    icon: const Icon(Icons.done_all_rounded),
                    onPressed: () => source.markRead(),
                  ),
              ],
            ),
            Expanded(
              child: source.items.isEmpty
                  ? Center(child: Text(isAr ? 'مفيش إشعارات' : 'No notifications', style: AppText.body(context)))
                  : RefreshIndicator(
                      onRefresh: source.refresh,
                      child: ListView.separated(
                        itemCount: source.items.length,
                        separatorBuilder: (_, __) => Divider(height: 1, color: colors.border),
                        itemBuilder: (context, i) {
                          final n = source.items[i];
                          return NotificationTile(
                            item: n,
                            onTap: () {
                              if (n.readAt == null) source.markRead([n.id]);
                              openNotifiedOrder(context, n.workOrderId);
                            },
                          );
                        },
                      ),
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

class NotificationTile extends StatelessWidget {
  final AppNotification item;
  final VoidCallback onTap;

  const NotificationTile({super.key, required this.item, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final colors = CmmsColors.of(context);
    final isAr = context.isArabic;
    final at = item.createdAt;
    final time = '${at.day}/${at.month}  ${at.hour.toString().padLeft(2, '0')}:${at.minute.toString().padLeft(2, '0')}';
    return Material(
      color: item.readAt == null ? colors.brand.withValues(alpha: 0.08) : Colors.transparent,
      child: ListTile(
        key: Key('notification_${item.id}'),
        contentPadding: const EdgeInsets.symmetric(horizontal: AppSpace.md),
        title: Text('${item.label(isAr)} · ${item.title}', maxLines: 2, overflow: TextOverflow.ellipsis),
        subtitle: Text(item.body.isEmpty ? time : '${item.body}\n$time', maxLines: 3, overflow: TextOverflow.ellipsis),
        onTap: onTap,
      ),
    );
  }
}
