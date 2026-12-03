import 'dart:async';
import 'package:flutter_bloc/flutter_bloc.dart';
import '../../../assets/presentation/cubit/machine_cubit.dart';
import '../../../assets/presentation/cubit/machine_state.dart';
import '../../../downtime/presentation/cubit/downtime_cubit.dart';
import '../../../downtime/presentation/cubit/downtime_state.dart';
import '../../../work_orders/presentation/cubit/work_order_cubit.dart';
import '../../../work_orders/presentation/cubit/work_order_state.dart';
import '../../../assets/domain/enums/department_type.dart';
import '../../../assets/domain/models/process_log_model.dart';
import '../../../assets/domain/repositories/machine_repository.dart';
import '../../domain/oee_calculator.dart';
import 'analytics_state.dart';

class AnalyticsCubit extends Cubit<AnalyticsState> {
  final MachineCubit machineCubit;
  final DowntimeCubit downtimeCubit;
  final WorkOrderCubit workOrderCubit;

  StreamSubscription? _machineSubscription;
  StreamSubscription? _downtimeSubscription;
  StreamSubscription? _workOrderSubscription;

  DepartmentType? _selectedDepartment;

  /// Logged process readings (real speed / output) per machine, loaded from the
  /// machine repository and fed to [OeeCalculator].
  final MachineRepository? _processLogSource;
  List<ProcessLogModel> _processLogs = const [];

  AnalyticsCubit({
    required this.machineCubit,
    required this.downtimeCubit,
    required this.workOrderCubit,
    MachineRepository? processLogSource,
  })  : _processLogSource = processLogSource ?? machineCubit.repository,
        super(AnalyticsInitial()) {
    _initSubscriptions();
    computeAnalytics();
    reloadProcessLogs();
  }

  void _initSubscriptions() {
    _machineSubscription = machineCubit.stream.listen((_) {
      computeAnalytics();
      reloadProcessLogs();
    });
    _downtimeSubscription = downtimeCubit.stream.listen((_) => computeAnalytics());
    _workOrderSubscription = workOrderCubit.stream.listen((_) => computeAnalytics());
  }

  /// Re-reads logged process readings and recomputes when they changed.
  Future<void> reloadProcessLogs() async {
    final source = _processLogSource;
    if (source == null) return;
    try {
      final machineState = machineCubit.state;
      if (machineState is! MachineLoaded) return;
      final logs = <ProcessLogModel>[];
      for (final machine in machineState.allMachines) {
        logs.addAll(await source.getProcessLogsForMachine(machine.id));
      }
      if (isClosed) return;
      final known = _processLogs.toSet();
      if (logs.length == known.length && logs.every(known.contains)) return;
      _processLogs = logs;
      computeAnalytics();
    } catch (_) {
      // Process-log storage unavailable: analytics keep the design fallback.
    }
  }

  void selectDepartment(DepartmentType? department) {
    _selectedDepartment = department;
    computeAnalytics();
  }

  void computeAnalytics() {
    final machineState = machineCubit.state;
    final downtimeState = downtimeCubit.state;
    final workOrderState = workOrderCubit.state;

    final machines = machineState is MachineLoaded ? machineState.allMachines : [];
    final downtimes = downtimeState is DowntimeLoaded ? downtimeState.allLogs : [];
    final workOrders = workOrderState is WorkOrderLoaded ? workOrderState.allWorkOrders : [];

    final analyticsData = OeeCalculator.calculate(
      machines: machines.cast(),
      downtimeLogs: downtimes.cast(),
      workOrders: workOrders.cast(),
      filterDepartment: _selectedDepartment,
      processLogs: _processLogs,
    );

    emit(AnalyticsLoaded(
      data: analyticsData,
      selectedDepartment: _selectedDepartment,
    ));
  }

  @override
  Future<void> close() {
    _machineSubscription?.cancel();
    _downtimeSubscription?.cancel();
    _workOrderSubscription?.cancel();
    return super.close();
  }
}
