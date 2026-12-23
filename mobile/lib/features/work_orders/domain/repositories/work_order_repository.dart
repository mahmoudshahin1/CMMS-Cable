import '../models/work_order_model.dart';
import '../models/spare_part_model.dart';
import '../models/repair_step_model.dart';
import '../enums/work_order_status.dart';
import '../../../auth/domain/models/user_model.dart';

abstract class WorkOrderRepository {
  Future<List<WorkOrderModel>> getAllWorkOrders();
  Future<WorkOrderModel?> getWorkOrderById(String id);

  /// Reads the order from the server into the phone. Unsent changes are kept,
  /// and without a connection the phone's own copy is the answer.
  Future<WorkOrderModel?> refreshWorkOrder(String id);
  Future<List<WorkOrderModel>> getWorkOrdersByStatus(WorkOrderStatus status);
  Future<List<WorkOrderModel>> getWorkOrdersForTechnician(String technicianId);
  Future<WorkOrderModel> createWorkOrder(WorkOrderModel workOrder, {UserModel? caller});
  Future<void> updateWorkOrderStatus(String workOrderId, WorkOrderStatus status, {UserModel? caller});
  Future<void> assignTechnician(
    String workOrderId,
    String technicianId,
    String supervisorId, {
    UserModel? caller,
    String? technicianName,
  });
  Future<void> startRepair(String workOrderId, {required UserModel caller});
  Future<void> addSparePart(
    String workOrderId,
    SparePartModel sparePart, {
    UserModel? caller,
    String? sparePartId,
  });
  Future<void> completeWorkOrder(
    String workOrderId, {
    required String rootCause,
    required String actionsTaken,
    List<RepairStepModel>? repairSteps,
    String? repairVoiceUrl,
    String? failureCode,
    List<String>? failureCategories,
    int? downtimeMinutes,
    UserModel? caller,
  });
  Future<void> setPendingParts(
    String workOrderId, {
    required String note,
    String reason,
    required UserModel caller,
  });
  Future<void> resumeWorkOrder(
    String workOrderId, {
    required UserModel caller,
  });
  Future<void> rejectCompletion(
    String workOrderId, {
    required String reason,
    required UserModel caller,
  });
  Future<void> reopenWorkOrder(
    String workOrderId, {
    required String reason,
    required UserModel caller,
  });
  Future<void> confirmTestRun(
    String workOrderId, {
    required UserModel caller,
    String outcome = 'fixed',
    String? comments,
    int? confirmedDowntimeMinutes,
  });
  Future<void> approveAndClose(String workOrderId, {required UserModel caller});
}
