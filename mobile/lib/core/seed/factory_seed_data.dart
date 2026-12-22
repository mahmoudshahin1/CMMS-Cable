import '../../features/assets/domain/models/machine_model.dart';
import '../../features/auth/data/mock_users.dart';
import '../../features/auth/domain/models/user_model.dart';
import 'drawing_stranding_machines.dart';
import 'extrusion_ccv_machines.dart';
import 'assembly_armouring_machines.dart';
import 'rewinding_machines.dart';
import 'provisioned_users.dart';

class FactorySeedData {
  static List<MachineModel> getInitialMachines() {
    return [
      ...drawingStrandingMachines,
      ...extrusionCcvMachines,
      ...assemblyArmouringMachines,
      ...rewindingMachines,
    ];
  }

  static List<UserModel> getInitialUsers() {
    return [
      ...MockUsers.allMockUsers,
      ...provisionedUsers,
    ];
  }
}
