import '../../../../core/departments/department_catalog.dart';
import '../../../../core/factories/factory_catalog.dart';
import '../../domain/repositories/machine_repository.dart';
import '../../domain/models/machine_model.dart';
import '../../domain/enums/department_type.dart';
import '../../domain/enums/machine_status.dart';
import '../../domain/models/process_log_model.dart';
import '../datasources/machine_local_data_source.dart';
import '../datasources/hive_machine_local_data_source.dart';
import '../datasources/machine_remote_data_source.dart';

/// Repository orchestrator for Machines and Process Logs.
///
/// Coordinates between [MachineLocalDataSource] (Hive offline-first cache)
/// and optional [MachineRemoteDataSource] (Supabase remote backend).
class HiveMachineRepository implements MachineRepository {
  final MachineLocalDataSource _localDataSource;
  final MachineRemoteDataSource? _remoteDataSource;

  HiveMachineRepository({
    MachineLocalDataSource? localDataSource,
    MachineRemoteDataSource? remoteDataSource,
  })  : _localDataSource = localDataSource ?? HiveMachineLocalDataSource(),
        _remoteDataSource = remoteDataSource;

  @override
  Future<List<MachineModel>> getAllMachines() async {
    return _localDataSource.getAllMachines();
  }

  @override
  Future<List<MachineModel>> refreshFromRemote() async {
    if (_remoteDataSource != null) {
      try {
        final results = await Future.wait([
          _remoteDataSource.fetchMachines(),
          _remoteDataSource.fetchDepartments(),
          _remoteDataSource.fetchFactories(),
        ]);
        final remoteMachines = results[0] as List<MachineModel>;
        final remoteDepts = results[1] as List<Map<String, dynamic>>;
        final remoteFactories = results[2] as List<Map<String, dynamic>>;
        if (remoteFactories.isNotEmpty) {
          await FactoryCatalog.replaceAll(remoteFactories);
        }
        if (remoteDepts.isNotEmpty) {
          await DepartmentCatalog.replaceAll(remoteDepts);
        }
        final existing = await _localDataSource.getAllMachines();
        final remoteIds = remoteMachines.map((m) => m.id).toSet();
        await _localDataSource.cacheMachines(remoteMachines);
        for (final cached in existing) {
          if (!remoteIds.contains(cached.id)) {
            await _localDataSource.deleteMachine(cached.id);
          }
        }
      } catch (_) {
        // Fallback to local cache if network/remote fails
      }
    }
    return _localDataSource.getAllMachines();
  }

  @override
  Future<MachineModel?> getMachineById(String id) async {
    return _localDataSource.getMachineById(id);
  }

  @override
  Future<List<MachineModel>> getMachinesByDepartment(
      DepartmentType department) async {
    return _localDataSource.getMachinesByDepartment(department);
  }

  @override
  Future<List<MachineModel>> getMachinesByStatus(MachineStatus status) async {
    return _localDataSource.getMachinesByStatus(status);
  }

  @override
  Future<void> updateMachineStatus(
      String machineId, MachineStatus newStatus) async {
    final machine = await _localDataSource.getMachineById(machineId);
    if (machine != null) {
      final updated = machine.copyWith(status: newStatus);
      await _localDataSource.updateMachine(updated);
      _remoteDataSource?.syncMachine(updated);
    }
  }

  @override
  Future<void> saveProcessLog(ProcessLogModel log) async {
    await _localDataSource.saveProcessLog(log);

    // Update machine meter count and current speed in local cache
    final machine = await _localDataSource.getMachineById(log.machineId);
    if (machine != null) {
      final updatedMachine = machine.copyWith(
        currentSpeedMpm: log.speedMpm,
        totalMetersProduced: machine.totalMetersProduced + log.meterCount,
      );
      await _localDataSource.updateMachine(updatedMachine);
    }

    _remoteDataSource?.syncProcessLog(log);
  }

  @override
  Future<List<ProcessLogModel>> getProcessLogsForMachine(
      String machineId) async {
    return _localDataSource.getProcessLogsForMachine(machineId);
  }
}
