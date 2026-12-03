import 'package:flutter_test/flutter_test.dart';
import 'package:orning_and_evening_remembrances/features/assets/domain/enums/department_type.dart';

/// Every department code stored in factory_departments / machines.department
/// must resolve to a department with real Arabic and English names.
void main() {
  const factoryDepartments = [
    'drawing',
    'ccv',
    'stranding',
    'tapeArmour',
    'extrusion',
    'assembly',
    'screening',
  ];

  test('every factory department code resolves to a labelled DepartmentType', () {
    for (final code in factoryDepartments) {
      final dept = DepartmentTypeExtension.fromString(code);
      expect(dept, isNotNull, reason: code);
      expect(dept!.displayNameAr.trim(), isNotEmpty, reason: code);
      expect(dept.displayName.trim(), isNotEmpty, reason: code);
      expect(dept.displayName, isNot(equals(code)), reason: code);
    }
  });
}
