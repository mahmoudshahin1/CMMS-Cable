import 'package:equatable/equatable.dart';
import '../../../../core/sync/outbox/outbox_command.dart';
import '../../domain/models/work_order_model.dart';

abstract class WorkOrderState extends Equatable {
  const WorkOrderState();

  @override
  List<Object?> get props => [];
}

class WorkOrderInitial extends WorkOrderState {}

class WorkOrderLoading extends WorkOrderState {}

class WorkOrderLoaded extends WorkOrderState {
  final List<WorkOrderModel> allWorkOrders;
  final List<WorkOrderModel> activeWorkOrders;

  const WorkOrderLoaded({
    required this.allWorkOrders,
    required this.activeWorkOrders,
  });

  @override
  List<Object?> get props => [allWorkOrders, activeWorkOrders];
}

/// Something was refused, here or by the server. It is told once (see
/// RefusalListener) and the orders come back right after.
class WorkOrderError extends WorkOrderState {
  final String message;
  final String? messageAr;

  /// Never reached the server, so it can be sent again as it is.
  final OutboxCommand? unsent;
  final List<WorkOrderModel> previousWorkOrders;

  const WorkOrderError(
    this.message, {
    this.messageAr,
    this.unsent,
    this.previousWorkOrders = const [],
  });

  String text(bool isArabic) => isArabic ? messageAr ?? message : message;

  @override
  List<Object?> get props => [message, messageAr, unsent, previousWorkOrders];
}
