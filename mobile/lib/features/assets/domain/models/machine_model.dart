import 'package:equatable/equatable.dart';
import 'package:hive/hive.dart';
import '../../../../core/departments/department_catalog.dart';
import '../../../../core/factories/factory_catalog.dart';
import '../enums/department_type.dart';
import '../enums/machine_status.dart';

@HiveType(typeId: 4)
class MachineModel extends Equatable {
  @HiveField(0)
  final String id;

  @HiveField(1)
  final String code;

  @HiveField(2)
  final String name;

  @HiveField(3)
  final DepartmentType department;

  @HiveField(4)
  final MachineStatus status;

  @HiveField(5)
  final String subCategory;

  @HiveField(6)
  final double currentSpeedMpm;

  @HiveField(7)
  final double totalMetersProduced;

  @HiveField(8)
  final DateTime? lastMaintenanceAt;

  @HiveField(9)
  final String departmentCode;

  @HiveField(10)
  final String factoryCode;

  const MachineModel({
    required this.id,
    required this.code,
    required this.name,
    required this.department,
    required this.status,
    required this.subCategory,
    this.currentSpeedMpm = 0.0,
    this.totalMetersProduced = 0.0,
    this.lastMaintenanceAt,
    String? departmentCode,
    String? factoryCode,
  })  : departmentCode = departmentCode ?? '',
        factoryCode = (factoryCode == null || factoryCode == '')
            ? 'power'
            : factoryCode;

  /// Effective factory code (`'power'` or `'telecom'`).
  String get effectiveFactoryCode =>
      factoryCode.trim().isNotEmpty ? factoryCode.trim().toLowerCase() : 'power';

  /// Dynamic localized factory label from [FactoryCatalog].
  String factoryLabel(bool isArabic) =>
      FactoryCatalog.labelFor(effectiveFactoryCode, isArabic: isArabic);

  /// Raw department code from `machines.department` (falls back to [department.code]).
  String get effectiveDepartmentCode =>
      departmentCode.trim().isNotEmpty ? departmentCode.trim() : department.code;

  /// Dynamic localized department label from [DepartmentCatalog].
  String departmentLabel(bool isArabic) =>
      DepartmentCatalog.labelFor(effectiveDepartmentCode, isArabic: isArabic);

  MachineModel copyWith({
    String? id,
    String? code,
    String? name,
    DepartmentType? department,
    MachineStatus? status,
    String? subCategory,
    double? currentSpeedMpm,
    double? totalMetersProduced,
    DateTime? lastMaintenanceAt,
    String? departmentCode,
    String? factoryCode,
  }) {
    return MachineModel(
      id: id ?? this.id,
      code: code ?? this.code,
      name: name ?? this.name,
      department: department ?? this.department,
      status: status ?? this.status,
      subCategory: subCategory ?? this.subCategory,
      currentSpeedMpm: currentSpeedMpm ?? this.currentSpeedMpm,
      totalMetersProduced: totalMetersProduced ?? this.totalMetersProduced,
      lastMaintenanceAt: lastMaintenanceAt ?? this.lastMaintenanceAt,
      departmentCode: departmentCode ?? this.departmentCode,
      factoryCode: factoryCode ?? this.factoryCode,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'code': code,
      'name': name,
      'department': department.name,
      'departmentCode': effectiveDepartmentCode,
      'factoryCode': effectiveFactoryCode,
      'status': status.name,
      'subCategory': subCategory,
      'currentSpeedMpm': currentSpeedMpm,
      'totalMetersProduced': totalMetersProduced,
      'lastMaintenanceAt': lastMaintenanceAt?.toIso8601String(),
    };
  }

  factory MachineModel.fromJson(Map<String, dynamic> json) {
    final rawCode = (json['departmentCode'] as String?) ??
        (json['department'] as String?) ??
        '';
    return MachineModel(
      id: json['id'] as String,
      code: json['code'] as String,
      name: json['name'] as String,
      department: DepartmentTypeExtension.fromString(
            json['department'] as String?,
          ) ??
          DepartmentType.drawing,
      departmentCode: rawCode,
      factoryCode: (json['factoryCode'] as String?) ??
          (json['factory_code'] as String?) ??
          'power',
      status: MachineStatus.values.firstWhere(
        (e) => e.name == json['status'],
        orElse: () => MachineStatus.running,
      ),
      subCategory: json['subCategory'] as String? ?? '',
      currentSpeedMpm: (json['currentSpeedMpm'] as num?)?.toDouble() ?? 0.0,
      totalMetersProduced: (json['totalMetersProduced'] as num?)?.toDouble() ?? 0.0,
      lastMaintenanceAt: json['lastMaintenanceAt'] != null
          ? DateTime.parse(json['lastMaintenanceAt'] as String)
          : null,
    );
  }

  @override
  List<Object?> get props => [
        id,
        code,
        name,
        department,
        effectiveDepartmentCode,
        effectiveFactoryCode,
        status,
        subCategory,
        currentSpeedMpm,
        totalMetersProduced,
        lastMaintenanceAt,
      ];
}
