import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:orning_and_evening_remembrances/core/auth/shift_session.dart';
import 'package:orning_and_evening_remembrances/core/config/app_config.dart';
import 'package:orning_and_evening_remembrances/core/database/hive_boxes.dart';
import 'package:orning_and_evening_remembrances/features/auth/domain/enums/user_role.dart';
import 'package:orning_and_evening_remembrances/features/auth/domain/models/user_model.dart';
import 'package:orning_and_evening_remembrances/features/auth/domain/repositories/auth_repository.dart';
import 'package:orning_and_evening_remembrances/features/auth/presentation/cubit/auth_cubit.dart';
import 'package:orning_and_evening_remembrances/features/auth/presentation/cubit/auth_state.dart';

class _Repo extends Fake implements AuthRepository {
  int signOuts = 0;

  @override
  Future<void> signOut() async => signOuts++;
}

void main() {
  late Directory dir;
  late _Repo repo;
  var reachable = false;

  DateTime at(int hour, [int minute = 0]) => DateTime(2027, 1, 4, hour, minute);

  setUpAll(() async {
    dir = await Directory.systemTemp.createTemp('cmms_signout_test_');
    Hive.init(dir.path);
    await Hive.openBox(HiveBoxes.settingsBox);
  });
  tearDownAll(() async {
    await Hive.close();
    if (dir.existsSync()) dir.deleteSync(recursive: true);
  });
  setUp(() async {
    AppConfig.instance.setForTest(null);
    await ShiftSession.instance.end();
    await Hive.box(HiveBoxes.settingsBox).clear();
    repo = _Repo();
  });

  Future<AuthCubit> signedInAtEight() async {
    final cubit = AuthCubit(repo, serverReachable: () async => reachable);
    await Future<void>.delayed(Duration.zero);
    await ShiftSession.instance.begin(at(8));
    cubit.switchUser(const UserModel(id: 'u1', name: 'n', email: 'e', role: UserRole.operator));
    addTearDown(cubit.close);
    return cubit;
  }

  test('the shift change waits for the server, then signs out', () async {
    final cubit = await signedInAtEight();

    reachable = false;
    expect(await cubit.endShiftIfOver(now: at(15, 31), isArabic: true), isFalse);
    expect(cubit.state, isA<Authenticated>());

    reachable = true;
    expect(await cubit.endShiftIfOver(now: at(15, 31), isArabic: true), isTrue);
    expect(cubit.state, isA<AuthError>());
    expect(repo.signOuts, 1);
  });

  test('nothing happens before the change', () async {
    final cubit = await signedInAtEight();
    reachable = true;

    expect(await cubit.endShiftIfOver(now: at(15), isArabic: true), isFalse);
    expect(cubit.state, isA<Authenticated>());
  });
}
