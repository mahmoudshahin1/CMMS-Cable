import 'package:flutter/material.dart';

import '../../core/localization/app_strings.dart';
import 'notification_center.dart';
import 'notifications_screen.dart';

/// The bell in every top bar, with the number not read yet. Nothing when signed out.
class NotificationBell extends StatelessWidget {
  final Color color;
  final NotificationCenter? center;

  const NotificationBell({super.key, required this.color, this.center});

  @override
  Widget build(BuildContext context) {
    final source = center ?? NotificationCenter.instance;
    return ListenableBuilder(
      listenable: source,
      builder: (context, _) {
        if (!source.active) return const SizedBox.shrink();
        final unread = source.unread;
        return IconButton(
          key: const Key('notification_bell'),
          tooltip: context.isArabic ? 'الإشعارات' : 'Notifications',
          constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
          onPressed: () => Navigator.of(context).push(
            MaterialPageRoute<void>(builder: (_) => NotificationsScreen(center: source)),
          ),
          icon: Badge(
            isLabelVisible: unread > 0,
            label: Text(unread > 99 ? '99+' : '$unread'),
            child: Icon(Icons.notifications_rounded, color: color),
          ),
        );
      },
    );
  }
}
