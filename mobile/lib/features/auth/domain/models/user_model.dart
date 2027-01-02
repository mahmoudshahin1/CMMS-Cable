import 'package:equatable/equatable.dart';
import 'package:hive/hive.dart';
import '../../../../core/database/hive_boxes.dart';
import '../../../../core/departments/department_catalog.dart';
import '../../../../core/factories/factory_catalog.dart';
import '../enums/user_role.dart';
import '../../../assets/domain/enums/department_type.dart';
import '../../../assets/domain/models/machine_model.dart';

@HiveType(typeId: 1)
class UserModel extends Equatable {
  @HiveField(0)
  final String id;

  @HiveField(1)
  final String name;

  @HiveField(2)
  final String email;

  @HiveField(3)
  final UserRole role;

  @HiveField(4)
  final DepartmentType? _department;

  @HiveField(5)
  final String? speciality; // e.g. 'Electrical' or 'Mechanical'

  @HiveField(6)
  final String? employeeCode;

  @HiveField(7)
  final List<DepartmentType> extraDepartments;

  @HiveField(8)
  final bool mustChangePassword;

  @HiveField(9)
  final String? _departmentCode;

  @HiveField(10)
  final List<String> extraDepartmentCodes;

  @HiveField(11)
  final String? factoryCode;

  @HiveField(12)
  final List<String> factoryAccess;

  @HiveField(13)
  final String scopeLevel;

  @HiveField(14)
  final List<String> assignedMachineIds;

  /// The shift the admin gave this person: 1, 2, 3, or null for none.
  @HiveField(15)
  final int? shift;

  const UserModel({
    required this.id,
    required this.name,
    required this.email,
    required this.role,
    DepartmentType? department,
    this.speciality,
    this.employeeCode,
    this.extraDepartments = const [],
    this.mustChangePassword = false,
    String? departmentCode,
    List<String>? extraDepartmentCodes,
    this.factoryCode,
    this.factoryAccess = const [],
    this.scopeLevel = 'department',
    this.assignedMachineIds = const [],
    this.shift,
  })  : _department = department,
        _departmentCode = departmentCode,
        extraDepartmentCodes = extraDepartmentCodes ?? const [];

  /// Raw primary department code (supports dynamically added departments).
  String? get effectiveDepartmentCode {
    final raw = _departmentCode?.trim() ?? '';
    if (raw.isNotEmpty) return raw;
    return department?.code;
  }

  /// All department codes owned by this user (primary + extra).
  List<String> get allDepartmentCodes {
    final list = <String>[];
    final primary = effectiveDepartmentCode;
    if (primary != null && primary.isNotEmpty) {
      list.add(primary.toLowerCase());
    }
    for (final c in extraDepartmentCodes) {
      final clean = c.trim().toLowerCase();
      if (clean.isNotEmpty && !list.contains(clean)) list.add(clean);
    }
    // The enum is only a guess for departments it does not know, so the codes win.
    if (extraDepartmentCodes.isEmpty) {
      for (final d in extraDepartments) {
        final clean = d.code.toLowerCase();
        if (!list.contains(clean)) list.add(clean);
      }
    }
    return list;
  }

  /// True when [code] matches the user's primary or extra department codes.
  bool ownsDepartmentCode(String? code) {
    final clean = code?.trim().toLowerCase() ?? '';
    if (clean.isEmpty) return false;
    return allDepartmentCodes.contains(clean);
  }

  /// Effective accessible factory codes (`['power']`, `['telecom']`, or both).
  List<String> get accessibleFactoryCodes {
    if (role == UserRole.plantManager || scopeLevel == 'all_factories') {
      final all = FactoryCatalog.getAll().map((f) => f.code).toList();
      return all.isNotEmpty ? all : const ['power', 'telecom'];
    }
    final list = <String>[];
    for (final f in factoryAccess) {
      final clean = f.trim().toLowerCase();
      if (clean.isNotEmpty && !list.contains(clean)) list.add(clean);
    }
    final primary = factoryCode?.trim().toLowerCase() ?? '';
    if (primary.isNotEmpty && !list.contains(primary)) list.add(primary);
    // As on the server: holding a department gives its factory, with no grant
    // of its own. Maintenance works in every factory and is left to the rule below.
    if (!role.isMaintenanceLead && role != UserRole.maintenanceTech) {
      for (final code in [_departmentCode, ...extraDepartmentCodes]) {
        final clean = code?.trim().toLowerCase() ?? '';
        if (clean.isEmpty) continue;
        final factory = _factoryOfDepartment(clean);
        if (!list.contains(factory)) list.add(factory);
      }
    }
    if (list.isEmpty) {
      if (role.isMaintenanceLead ||
          role == UserRole.maintenanceTech ||
          role == UserRole.plantManager) {
        return const ['power', 'telecom'];
      }
      return const ['power'];
    }
    return list;
  }

  static String _factoryOfDepartment(String code) {
    // The prefix answers even before the departments have synced.
    if (code.startsWith('tel_') || code.startsWith('telecom_')) return 'telecom';
    for (final d in DepartmentCatalog.getAll()) {
      if (d.code.toLowerCase() == code) return d.factoryCode;
    }
    return 'power';
  }

  /// True when the user can access more than one factory (shows factory switcher).
  bool get isCrossFactory =>
      role == UserRole.plantManager ||
      scopeLevel == 'all_factories' ||
      accessibleFactoryCodes.length > 1;

  bool canAccessFactory(String? code) {
    final clean = code?.trim().toLowerCase() ?? '';
    if (clean.isEmpty) return true;
    return role == UserRole.plantManager ||
        scopeLevel == 'all_factories' ||
        accessibleFactoryCodes.contains(clean);
  }

  /// Machine IDs assigned to this user (from profile + live Hive cache).
  List<String> get effectiveAssignedMachineIds {
    final set = <String>{...assignedMachineIds};
    try {
      if (Hive.isBoxOpen(HiveBoxes.userMachineAssignmentsBox)) {
        final box = Hive.box(HiveBoxes.userMachineAssignmentsBox);
        final cached = box.get(id);
        if (cached is List) {
          for (final item in cached) {
            final s = item?.toString().trim() ?? '';
            if (s.isNotEmpty) set.add(s);
          }
        }
      }
    } catch (_) {}
    return set.toList();
  }

  /// Whether this user is authorized to act (report / confirm / close) on [machine].
  bool canActOnMachine(MachineModel machine) {
    if (!canAccessFactory(machine.effectiveFactoryCode)) return false;
    if (role == UserRole.plantManager ||
        scopeLevel == 'all_factories' ||
        role.isMaintenanceLead ||
        role == UserRole.plantManager) {
      return true;
    }
    if (scopeLevel == 'factory') return true;
    final assigned = effectiveAssignedMachineIds;
    if (scopeLevel == 'machine') {
      return assigned.contains(machine.id) || assigned.contains(machine.code);
    }
    if (assigned.isNotEmpty &&
        (assigned.contains(machine.id) || assigned.contains(machine.code))) {
      return true;
    }
    if (allDepartmentCodes.isEmpty && assigned.isEmpty) {
      return true;
    }
    return ownsDepartmentCode(machine.effectiveDepartmentCode);
  }

  /// Effective department — automatically resolved for line operators if omitted or null.
  DepartmentType? get department {
    if (_department != null) return _department;
    if (role == UserRole.operator) {
      return DepartmentTypeExtension.resolveOperatorDepartment(
        email: email,
        id: id,
        name: name,
        employeeCode: employeeCode,
      );
    }
    return null;
  }

  /// All departments owned by this user (primary + extra_departments).
  List<DepartmentType> get allDepartments {
    final primary = department;
    final list = <DepartmentType>[if (primary != null) primary];
    for (final d in extraDepartments) {
      if (!list.contains(d)) list.add(d);
    }
    return list;
  }

  /// True when [dept] is the user's primary department or in [extraDepartments].
  bool ownsDepartment(DepartmentType? dept) =>
      dept != null && allDepartments.contains(dept);

  /// Alias for [name]
  String get fullName => name;

  UserModel copyWith({
    String? id,
    String? name,
    String? email,
    UserRole? role,
    DepartmentType? department,
    String? speciality,
    String? employeeCode,
    List<DepartmentType>? extraDepartments,
    bool? mustChangePassword,
    String? departmentCode,
    List<String>? extraDepartmentCodes,
    String? factoryCode,
    List<String>? factoryAccess,
    String? scopeLevel,
    List<String>? assignedMachineIds,
    int? shift,
  }) {
    return UserModel(
      id: id ?? this.id,
      name: name ?? this.name,
      email: email ?? this.email,
      role: role ?? this.role,
      department: department ?? this.department,
      speciality: speciality ?? this.speciality,
      employeeCode: employeeCode ?? this.employeeCode,
      extraDepartments: extraDepartments ?? this.extraDepartments,
      mustChangePassword: mustChangePassword ?? this.mustChangePassword,
      departmentCode: departmentCode ?? _departmentCode,
      extraDepartmentCodes: extraDepartmentCodes ?? this.extraDepartmentCodes,
      factoryCode: factoryCode ?? this.factoryCode,
      factoryAccess: factoryAccess ?? this.factoryAccess,
      scopeLevel: scopeLevel ?? this.scopeLevel,
      assignedMachineIds: assignedMachineIds ?? this.assignedMachineIds,
      shift: shift ?? this.shift,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'name': name,
      'email': email,
      'role': role.name,
      'department': department?.name,
      'speciality': speciality,
      'employee_code': employeeCode,
      'extra_departments': extraDepartments.map((d) => d.name).toList(),
      'must_change_password': mustChangePassword,
      'shift': shift,
    };
  }

  factory UserModel.fromJson(Map<String, dynamic> json) {
    final role = UserRole.values.firstWhere(
      (e) => e.name == json['role'],
      orElse: () => UserRole.operator,
    );
    final rawDept = json['department'] as String?;
    DepartmentType? department = DepartmentTypeExtension.fromString(rawDept);
    if (department == null && role == UserRole.operator) {
      department = DepartmentTypeExtension.resolveOperatorDepartment(
        email: json['email'] as String?,
        id: json['id'] as String?,
        name: json['name'] as String?,
        employeeCode: json['employee_code'] as String?,
      );
    }
    return UserModel(
      id: json['id'] as String,
      name: json['name'] as String,
      email: json['email'] as String,
      role: role,
      department: department,
      speciality: json['speciality'] as String?,
      employeeCode: json['employee_code'] as String?,
      extraDepartments: (json['extra_departments'] as List<dynamic>?)
              ?.map((e) => DepartmentTypeExtension.fromString(e?.toString()))
              .whereType<DepartmentType>()
              .toList() ??
          const [],
      mustChangePassword: json['must_change_password'] == true,
      shift: (json['shift'] as num?)?.toInt(),
    );
  }

  /// Creates a [UserModel] from a Supabase `public.user_profiles` row.
  ///
  /// Expected columns: `id`, `full_name`, `role`, `specialty`, `employee_code`, `department`.
  /// The [email] must be passed separately (from `auth.users`).
  factory UserModel.fromSupabaseProfile(
    Map<String, dynamic> profile, {
    required String email,
  }) {
    final roleStr = (profile['role'] as String?)?.toLowerCase() ?? '';
    final specialtyStr = (profile['specialty'] as String?) ??
        (profile['speciality'] as String?) ??
        '';
    final deptStr = profile['department'] as String?;
    final role = _parseSupabaseRole(roleStr);

    DepartmentType? department = DepartmentTypeExtension.fromString(deptStr);
    if (department == null && role == UserRole.operator) {
      department = DepartmentTypeExtension.resolveOperatorDepartment(
        email: email,
        id: profile['id'] as String?,
        name: (profile['full_name'] as String?) ?? (profile['name'] as String?),
        employeeCode: profile['employee_code'] as String?,
      );
    }

    final id = profile['id'] as String? ?? '';
    final rawName = (profile['full_name'] as String?) ??
        (profile['name'] as String?) ??
        '';
    final effectiveName = rawName.isNotEmpty
        ? rawName
        : (email.isNotEmpty && email.contains('@') ? email.split('@').first : 'User');

    final effectiveEmail = email.isNotEmpty
        ? email
        : (profile['email'] as String? ?? '');

    final rawExtra = (profile['extra_departments'] as List<dynamic>?)
            ?.map((e) => DepartmentTypeExtension.fromString(e?.toString()))
            .whereType<DepartmentType>()
            .toList() ??
        const <DepartmentType>[];

    return UserModel(
      id: id,
      name: effectiveName,
      email: effectiveEmail,
      role: role,
      department: department,
      departmentCode: deptStr?.trim(),
      speciality: specialtyStr.isNotEmpty ? specialtyStr : null,
      employeeCode: profile['employee_code'] as String?,
      extraDepartments: rawExtra,
      extraDepartmentCodes: (profile['extra_departments'] as List<dynamic>?)
              ?.map((e) => e?.toString().trim() ?? '')
              .where((e) => e.isNotEmpty)
              .toList() ??
          const <String>[],
      mustChangePassword: profile['must_change_password'] == true,
      factoryCode: (profile['factory_code'] as String?)?.trim().toLowerCase(),
      factoryAccess: (profile['factory_access'] as List<dynamic>?)
              ?.map((e) => e?.toString().trim().toLowerCase() ?? '')
              .where((e) => e.isNotEmpty)
              .toList() ??
          const <String>[],
      scopeLevel: (profile['scope_level'] as String?)?.trim() ?? 'department',
      assignedMachineIds: (profile['assigned_machine_ids'] as List<dynamic>?)
              ?.map((e) => e?.toString().trim() ?? '')
              .where((e) => e.isNotEmpty)
              .toList() ??
          const <String>[],
      shift: (profile['shift'] as num?)?.toInt(),
    );
  }

  /// Maps Supabase role strings to [UserRole] enum values.
  static UserRole _parseSupabaseRole(String role) {
    switch (role.toUpperCase()) {
      case 'ADMIN':
        return UserRole.plantManager;
      case 'SUPERVISOR':
        return UserRole.maintenanceSupervisor;
      case 'TECHNICIAN':
        return UserRole.maintenanceTech;
      case 'OPERATOR':
        return UserRole.operator;
      // Extended roles from existing system
      case 'MAINTENANCE_SUPERVISOR':
        return UserRole.maintenanceSupervisor;
      case 'MAINTENANCE_ENGINEER':
        return UserRole.maintenanceEngineer;
      case 'PRODUCTION_SUPERVISOR':
        return UserRole.productionSupervisor;
      case 'PRODUCTION_ENGINEER':
        return UserRole.productionEngineer;
      case 'MAINTENANCE_TECH':
        return UserRole.maintenanceTech;
      case 'PLANT_MANAGER':
        return UserRole.plantManager;
      default:
        return UserRole.operator;
    }
  }

  @override
  List<Object?> get props => [
    id,
    name,
    email,
    role,
    department,
    speciality,
    employeeCode,
    extraDepartments,
    mustChangePassword,
    allDepartmentCodes,
    factoryCode,
    factoryAccess,
    scopeLevel,
    assignedMachineIds,
    shift,
  ];
}

