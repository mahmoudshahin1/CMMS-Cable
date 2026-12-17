import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'machine_state.dart';
import '../../domain/repositories/machine_repository.dart';
import '../../domain/enums/department_type.dart';
import '../../domain/enums/machine_status.dart';
import '../../domain/models/machine_model.dart';
import '../../domain/models/process_log_model.dart';
import '../../../../core/database/hive_boxes.dart';
import '../../../../core/sync/models/sync_status.dart';
import '../../../../core/sync/realtime/supabase_realtime_sync_service.dart';
import '../../../../core/sync/delta/delta_sync_coordinator.dart';

class MachineCubit extends Cubit<MachineState> {
  final MachineRepository repository;
  final SupabaseRealtimeSyncService? realtimeSync;
  final DeltaSyncCoordinator? deltaSync;

  StreamSubscription<String>? _realtimeSub;
  StreamSubscription<SyncStatus>? _deltaSub;
  ValueListenable<Box<MachineModel>>? _machinesBoxListenable;
  ValueListenable<Box<dynamic>>? _departmentsBoxListenable;
  VoidCallback? _hiveListener;

  MachineCubit(
    this.repository, {
    this.realtimeSync,
    this.deltaSync,
  }) : super(MachineInitial()) {
    _initSyncSubscriptions();
  }

  void _initSyncSubscriptions() {
    _realtimeSub = realtimeSync?.onRealtimeChange.listen((event) {
      if (event.startsWith('machines:') ||
          event.startsWith('departments:') ||
          event.startsWith('factories:') ||
          event.startsWith('assignments:')) {
        loadMachines(silent: true);
      }
    });

    _deltaSub = deltaSync?.statusStream.listen((status) {
      if (status.state == SyncState.success) {
        loadMachines(silent: true);
      }
    });

    // Live Hive listeners so any cache upsert/delete/rename updates the UI immediately.
    _hiveListener = () {
      if (!isClosed) {
        loadMachines(silent: true);
      }
    };
    try {
      if (Hive.isBoxOpen(HiveBoxes.machinesBox)) {
        _machinesBoxListenable =
            Hive.box<MachineModel>(HiveBoxes.machinesBox).listenable();
        _machinesBoxListenable!.addListener(_hiveListener!);
      }
      if (Hive.isBoxOpen(HiveBoxes.departmentsBox)) {
        _departmentsBoxListenable =
            Hive.box(HiveBoxes.departmentsBox).listenable();
        _departmentsBoxListenable!.addListener(_hiveListener!);
      }
    } catch (_) {
      // Hive may not be open in pure unit tests.
    }
  }

  Future<void> loadMachines({bool forceRemote = false, bool silent = false}) async {
    final currentState = state;
    String? currentFactory;
    DepartmentType? currentDept;
    String? currentDeptCode;
    MachineStatus? currentStatus;

    if (currentState is MachineLoaded) {
      currentFactory = currentState.selectedFactoryCode;
      currentDept = currentState.selectedDepartment;
      currentDeptCode = currentState.selectedDepartmentCode;
      currentStatus = currentState.selectedStatusFilter;
    }

    if (!silent) {
      emit(MachineLoading());
    }

    try {
      final machines = forceRemote
          ? await repository.refreshFromRemote()
          : await repository.getAllMachines();

      final effectiveCode = currentDeptCode ?? currentDept?.code;
      final filtered = _applyFilters(
        machines,
        currentFactory,
        effectiveCode,
        currentStatus,
      );

      emit(MachineLoaded(
        allMachines: machines,
        filteredMachines: filtered,
        selectedFactoryCode: currentFactory,
        selectedDepartment: currentDept,
        selectedDepartmentCode: effectiveCode,
        selectedStatusFilter: currentStatus,
      ));
    } catch (e) {
      emit(MachineError('Failed to load machines: ${e.toString()}'));
    }
  }

  void filterByFactory(String? factoryCode) {
    if (state is MachineLoaded) {
      final current = state as MachineLoaded;
      final cleanFactory = (factoryCode != null &&
              factoryCode.trim().isNotEmpty &&
              factoryCode.trim().toLowerCase() != 'all')
          ? factoryCode.trim().toLowerCase()
          : null;
      emit(current.copyWith(
        filteredMachines: _applyFilters(
          current.allMachines,
          cleanFactory,
          null,
          current.selectedStatusFilter,
        ),
        selectedFactoryCode: cleanFactory,
        clearFactory: cleanFactory == null,
        clearDepartment: true,
      ));
    }
  }

  void filterByDepartment(DepartmentType? department) {
    filterByDepartmentCode(department?.code);
  }

  void filterByDepartmentCode(String? departmentCode) {
    if (state is MachineLoaded) {
      final current = state as MachineLoaded;
      final cleanCode =
          (departmentCode != null && departmentCode.trim().isNotEmpty)
              ? departmentCode.trim()
              : null;
      final enumMatch = DepartmentTypeExtension.fromString(cleanCode);
      emit(current.copyWith(
        filteredMachines: _applyFilters(
          current.allMachines,
          current.selectedFactoryCode,
          cleanCode,
          current.selectedStatusFilter,
        ),
        selectedDepartment: enumMatch,
        selectedDepartmentCode: cleanCode,
        clearDepartment: cleanCode == null,
      ));
    }
  }

  void filterByStatus(MachineStatus? status) {
    if (state is MachineLoaded) {
      final current = state as MachineLoaded;
      final effectiveCode =
          current.selectedDepartmentCode ?? current.selectedDepartment?.code;
      emit(current.copyWith(
        filteredMachines: _applyFilters(
          current.allMachines,
          current.selectedFactoryCode,
          effectiveCode,
          status,
        ),
        selectedStatusFilter: status,
        clearStatus: status == null,
      ));
    }
  }

  List<MachineModel> _applyFilters(
    List<MachineModel> all,
    String? factoryCode,
    String? deptCode,
    MachineStatus? status,
  ) {
    final cleanFactory = factoryCode?.trim().toLowerCase();
    final cleanCode = deptCode?.trim().toLowerCase();
    return all.where((m) {
      final matchesFactory = cleanFactory == null ||
          cleanFactory.isEmpty ||
          cleanFactory == 'all' ||
          m.effectiveFactoryCode == cleanFactory;
      final matchesDept = cleanCode == null ||
          cleanCode.isEmpty ||
          m.effectiveDepartmentCode.toLowerCase() == cleanCode;
      final matchesStatus = status == null || m.status == status;
      return matchesFactory && matchesDept && matchesStatus;
    }).toList();
  }

  Future<void> updateMachineStatus(String machineId, MachineStatus newStatus) async {
    try {
      await repository.updateMachineStatus(machineId, newStatus);
      await loadMachines(silent: true);
    } catch (e) {
      emit(MachineError('Failed to update machine status: ${e.toString()}'));
    }
  }

  Future<void> logRunningParameters(ProcessLogModel log) async {
    try {
      await repository.saveProcessLog(log);
      await loadMachines(silent: true);
    } catch (e) {
      emit(MachineError('Failed to log process parameters: ${e.toString()}'));
    }
  }

  @override
  Future<void> close() {
    if (_hiveListener != null) {
      _machinesBoxListenable?.removeListener(_hiveListener!);
      _departmentsBoxListenable?.removeListener(_hiveListener!);
    }
    _realtimeSub?.cancel();
    _deltaSub?.cancel();
    return super.close();
  }
}
