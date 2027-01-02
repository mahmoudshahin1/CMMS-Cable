import 'package:hive/hive.dart';
import '../../../features/auth/domain/models/user_model.dart';
import '../../../features/auth/domain/enums/user_role.dart';
import '../../../features/assets/domain/enums/department_type.dart';

/// Hive TypeAdapter for [UserModel]. TypeId = 1.
class UserModelAdapter extends TypeAdapter<UserModel> {
  @override
  final int typeId = 1;

  @override
  UserModel read(BinaryReader reader) {
    final numOfFields = reader.readByte();
    final fields = <int, dynamic>{
      for (int i = 0; i < numOfFields; i++) reader.readByte(): reader.read(),
    };
    return UserModel(
      id: fields[0] as String,
      name: fields[1] as String,
      email: fields[2] as String,
      role: fields[3] as UserRole,
      department: fields[4] as DepartmentType?,
      speciality: fields[5] as String?,
      employeeCode: fields[6] as String?,
      extraDepartments: (fields[7] as List?)
              ?.map((e) => DepartmentTypeExtension.fromString(e?.toString()))
              .whereType<DepartmentType>()
              .toList() ??
          const [],
      mustChangePassword: fields[8] as bool? ?? false,
      departmentCode: fields[9] as String?,
      extraDepartmentCodes: (fields[10] as List?)
              ?.map((e) => e?.toString() ?? '')
              .where((e) => e.isNotEmpty)
              .toList() ??
          const [],
      factoryCode: fields[11] as String?,
      factoryAccess: (fields[12] as List?)
              ?.map((e) => e?.toString() ?? '')
              .where((e) => e.isNotEmpty)
              .toList() ??
          const [],
      scopeLevel: (fields[13] as String?) ?? 'department',
      assignedMachineIds: (fields[14] as List?)
              ?.map((e) => e?.toString() ?? '')
              .where((e) => e.isNotEmpty)
              .toList() ??
          const [],
      shift: fields[15] as int?,
    );
  }

  @override
  void write(BinaryWriter writer, UserModel obj) {
    writer
      ..writeByte(16)
      ..writeByte(0)
      ..write(obj.id)
      ..writeByte(1)
      ..write(obj.name)
      ..writeByte(2)
      ..write(obj.email)
      ..writeByte(3)
      ..write(obj.role)
      ..writeByte(4)
      ..write(obj.department)
      ..writeByte(5)
      ..write(obj.speciality)
      ..writeByte(6)
      ..write(obj.employeeCode)
      ..writeByte(7)
      ..write(obj.extraDepartments.map((d) => d.name).toList())
      ..writeByte(8)
      ..write(obj.mustChangePassword)
      ..writeByte(9)
      ..write(obj.effectiveDepartmentCode)
      ..writeByte(10)
      ..write(obj.extraDepartmentCodes)
      ..writeByte(11)
      ..write(obj.factoryCode)
      ..writeByte(12)
      ..write(obj.factoryAccess)
      ..writeByte(13)
      ..write(obj.scopeLevel)
      ..writeByte(14)
      ..write(obj.assignedMachineIds)
      ..writeByte(15)
      ..write(obj.shift);
  }
}
