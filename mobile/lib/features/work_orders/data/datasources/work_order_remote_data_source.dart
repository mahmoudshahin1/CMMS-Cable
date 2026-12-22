import '../../domain/models/work_order_model.dart';

/// Abstract contract for remote work order persistence (e.g. Supabase).
abstract class WorkOrderRemoteDataSource {
  /// Fetches all work orders from the remote backend.
  Future<List<WorkOrderModel>> fetchWorkOrders();

  /// Fetches a single work order by [id] from the remote backend.
  Future<WorkOrderModel?> fetchWorkOrderById(String id);

  /// Pushes a work order to the remote backend.
  Future<void> syncWorkOrder(WorkOrderModel workOrder);

  /// Deletes a work order from the remote backend.
  Future<void> deleteRemoteWorkOrder(String id);

  /// Executes a durable outbox command against the remote backend RPCs.
  Future<Map<String, dynamic>> executeCommand(dynamic command);

  /// Fetches work orders modified after [cursor] for delta synchronization.
  Future<List<WorkOrderModel>> fetchModifiedAfter(DateTime cursor);
}

/// Lists the ids this user can see on the server, so that a phone can drop
/// orders that were deleted there or moved to someone else.
abstract interface class WorkOrderIdSource {
  Future<Set<String>> fetchVisibleIds();
}

/// Offline-first fallback / stub for [WorkOrderRemoteDataSource].
class SupabaseWorkOrderRemoteDataSourceStub
    implements WorkOrderRemoteDataSource {
  const SupabaseWorkOrderRemoteDataSourceStub();

  @override
  Future<List<WorkOrderModel>> fetchWorkOrders() async => const [];

  @override
  Future<WorkOrderModel?> fetchWorkOrderById(String id) async => null;

  @override
  Future<void> syncWorkOrder(WorkOrderModel workOrder) async {
    // Queued for background sync when Supabase is online
  }

  @override
  Future<void> deleteRemoteWorkOrder(String id) async {
    // Queued for background sync
  }

  @override
  Future<Map<String, dynamic>> executeCommand(dynamic command) async => {};

  @override
  Future<List<WorkOrderModel>> fetchModifiedAfter(DateTime cursor) async =>
      const [];
}
