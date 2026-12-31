import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../core/localization/app_strings.dart';
import '../../core/notifications/push_notification_service.dart';
import '../auth/presentation/cubit/auth_cubit.dart';
import '../work_orders/domain/logic/repair_rights.dart';
import 'notification_center.dart';
import 'notifications_screen.dart';
import 'open_order.dart';

/// New notifications pop up with a sound and a buzz. Several arriving together,
/// or while one is open, share one window.
class NotificationPopups {
  NotificationPopups._();

  static final ValueNotifier<List<AppNotification>> _shown = ValueNotifier(const []);
  static bool _open = false;
  static BuildContext? _dialog;

  /// Arrived while the app was hidden, where the phone's own notification speaks.
  static final List<AppNotification> _waiting = [];

  static void show(GlobalKey<NavigatorState> navigator, List<AppNotification> fresh) {
    final context = navigator.currentContext;
    if (context == null) return;
    final user = context.read<AuthCubit>().currentUser;
    if (user == null || user.mustChangePassword) return;
    final life = WidgetsBinding.instance.lifecycleState;
    if (life != null && life != AppLifecycleState.resumed) {
      _waiting.addAll(fresh);
      return;
    }
    HapticFeedback.vibrate();
    PushNotificationService.instance.alert(fresh.first, context.isArabic);
    if (_open) {
      _shown.value = [...fresh, ..._shown.value];
      return;
    }
    _open = true;
    _shown.value = fresh;
    showDialog<void>(
      context: context,
      builder: (dialog) => NewNotificationsDialog(
        onBuilt: () => _dialog = dialog,
        items: _shown,
        mayStart: canExecuteRepairs(user),
        onOpen: (item, start) {
          NotificationCenter.instance.markRead([item.id]);
          final at = navigator.currentContext;
          if (at != null) openNotifiedOrder(at, item.workOrderId, start: start);
        },
      ),
    ).whenComplete(() {
      _open = false;
      _dialog = null;
    });
  }

  /// Back on screen: what is still unread from while it was hidden.
  static void flush(GlobalKey<NavigatorState> navigator) {
    final unread = {
      for (final n in NotificationCenter.instance.items)
        if (n.readAt == null) n.id,
    };
    final list = [
      for (final n in _waiting)
        if (unread.contains(n.id)) n,
    ];
    _waiting.clear();
    if (list.isNotEmpty) show(navigator, list);
  }

  /// This one was opened from the phone's notification.
  static void drop(String? id) {
    if (id == null) return;
    _waiting.removeWhere((n) => n.id == id);
    if (!_open) return;
    _shown.value = [
      for (final n in _shown.value)
        if (n.id != id) n,
    ];
    final dialog = _dialog;
    if (_shown.value.isEmpty && dialog != null && dialog.mounted) Navigator.of(dialog).pop();
  }

  static void clear() => _waiting.clear();
}

class NewNotificationsDialog extends StatelessWidget {
  final ValueNotifier<List<AppNotification>> items;
  final bool mayStart;
  final void Function(AppNotification item, bool start) onOpen;
  final VoidCallback? onBuilt;

  const NewNotificationsDialog({super.key, required this.items, required this.mayStart, required this.onOpen, this.onBuilt});

  @override
  Widget build(BuildContext context) {
    onBuilt?.call();
    final isAr = context.isArabic;
    return ValueListenableBuilder<List<AppNotification>>(
      valueListenable: items,
      builder: (context, list, _) {
        final single = list.length == 1 ? list.first : null;
        void go(AppNotification item, bool start) {
          Navigator.of(context).pop();
          onOpen(item, start);
        }

        return AlertDialog(
          key: const Key('new_notifications_dialog'),
          title: Text(single != null ? single.label(isAr) : (isAr ? '${list.length} إشعارات جديدة' : '${list.length} new notifications')),
          contentPadding: const EdgeInsets.symmetric(vertical: 8),
          content: SizedBox(
            width: 360,
            child: ListView(
              shrinkWrap: true,
              children: [for (final n in list) NotificationTile(item: n, onTap: () => go(n, false))],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.of(context).pop(), child: Text(isAr ? 'بعدين' : 'Later')),
            if (single != null) ...[
              OutlinedButton(
                key: const Key('notification_open'),
                onPressed: () => go(single, false),
                child: Text(isAr ? 'افتح' : 'Open'),
              ),
              if (mayStart && single.asksToStart)
                FilledButton(
                  key: const Key('notification_start'),
                  onPressed: () => go(single, true),
                  child: Text(isAr ? 'ابدأ الإصلاح' : 'Start the repair'),
                ),
            ],
          ],
        );
      },
    );
  }
}
