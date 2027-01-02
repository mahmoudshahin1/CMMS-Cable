import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../core/design/app_typography.dart';
import '../../core/design/components/components.dart';
import '../../core/di/service_locator.dart';
import '../../core/localization/app_strings.dart';
import '../auth/presentation/cubit/auth_cubit.dart';
import '../flows/my_answers_screen.dart';
import '../requests/presentation/screens/request_detail_screen.dart';
import '../work_orders/domain/enums/work_order_status.dart';
import '../work_orders/domain/logic/repair_rights.dart';
import '../work_orders/domain/repositories/work_order_repository.dart';
import '../work_orders/presentation/screens/work_order_detail_screen.dart';
import '../work_orders/presentation/start_repair.dart';
import 'notification_center.dart';

/// Opens what a notification is about.
Future<void> openNotification(BuildContext context, AppNotification item, {bool start = false}) async {
  if (!item.asksForAnswer && item.workOrderId.isNotEmpty) return openNotifiedOrder(context, item.workOrderId, start: start);
  final navigator = Navigator.of(context);
  if (item.asksForAnswer) {
    await navigator.push(MaterialPageRoute<void>(builder: (_) => const MyAnswersScreen()));
  } else if (item.subject == 'request') {
    await navigator.push(MaterialPageRoute<void>(builder: (_) => RequestDetailScreen(requestId: item.subjectId)));
  } else {
    // A notice about an internal stop says all there is to say: here in full.
    await showAppSheet<void>(
      context,
      title: item.title,
      subtitle: shortTime(item.createdAt),
      body: (sheet) => Text(item.body, style: AppText.body(sheet)),
    );
  }
}

/// Opens the report a notification is about, starting the repair first when asked.
Future<void> openNotifiedOrder(BuildContext context, String workOrderId, {bool start = false}) async {
  final orders = getIt<WorkOrderRepository>();
  final user = context.read<AuthCubit>().currentUser;
  final navigator = Navigator.of(context);
  final messenger = ScaffoldMessenger.of(context);
  final isAr = context.isArabic;
  // A new order is usually announced before the phone has it.
  var order = await orders.refreshWorkOrder(workOrderId).catchError((Object _) => null);
  order ??= await orders.getWorkOrderById(workOrderId);
  if (order == null) {
    messenger.showSnackBar(SnackBar(
      content: Text(isAr ? 'مقدرناش نفتح البلاغ. اتأكد من الشبكة وجرّب تاني.' : 'The report could not be opened. Check the network and try again.'),
    ));
    return;
  }
  if (start &&
      user != null &&
      context.mounted &&
      canExecuteRepairs(user) &&
      !isOtherTrade(order, user) &&
      (order.status == WorkOrderStatus.open || order.status == WorkOrderStatus.assigned)) {
    await startRepairNow(context, order, user);
    order = await orders.getWorkOrderById(workOrderId) ?? order;
  }
  if (!navigator.mounted) return;
  await navigator.push(MaterialPageRoute<void>(builder: (_) => WorkOrderDetailScreen(workOrder: order!)));
}
