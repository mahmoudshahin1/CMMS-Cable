import 'package:equatable/equatable.dart';
import '../../domain/models/machine_model.dart';
import '../../domain/enums/department_type.dart';
import '../../domain/enums/machine_status.dart';

abstract class MachineState extends Equatable {
  const MachineState();

  @override
  List<Object?> get props => [];
}

class MachineInitial extends MachineState {}

class MachineLoading extends MachineState {}

class MachineLoaded extends MachineState {
  final List<MachineModel> allMachines;
  final List<MachineModel> filteredMachines;
  final String? selectedFactoryCode;
  final DepartmentType? selectedDepartment;
  final String? selectedDepartmentCode;
  final MachineStatus? selectedStatusFilter;

  const MachineLoaded({
    required this.allMachines,
    required this.filteredMachines,
    this.selectedFactoryCode,
    this.selectedDepartment,
    this.selectedDepartmentCode,
    this.selectedStatusFilter,
  });

  MachineLoaded copyWith({
    List<MachineModel>? allMachines,
    List<MachineModel>? filteredMachines,
    String? selectedFactoryCode,
    bool clearFactory = false,
    DepartmentType? selectedDepartment,
    String? selectedDepartmentCode,
    bool clearDepartment = false,
    MachineStatus? selectedStatusFilter,
    bool clearStatus = false,
  }) {
    return MachineLoaded(
      allMachines: allMachines ?? this.allMachines,
      filteredMachines: filteredMachines ?? this.filteredMachines,
      selectedFactoryCode: clearFactory
          ? null
          : (selectedFactoryCode ?? this.selectedFactoryCode),
      selectedDepartment: clearDepartment
          ? null
          : (selectedDepartment ?? this.selectedDepartment),
      selectedDepartmentCode: clearDepartment
          ? null
          : (selectedDepartmentCode ?? this.selectedDepartmentCode),
      selectedStatusFilter: clearStatus
          ? null
          : (selectedStatusFilter ?? this.selectedStatusFilter),
    );
  }

  @override
  List<Object?> get props => [
        allMachines,
        filteredMachines,
        selectedFactoryCode,
        selectedDepartment,
        selectedDepartmentCode,
        selectedStatusFilter,
      ];
}

class MachineError extends MachineState {
  final String message;

  const MachineError(this.message);

  @override
  List<Object?> get props => [message];
}
