import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orning_and_evening_remembrances/core/scope/factory_scope_cubit.dart';
import 'package:orning_and_evening_remembrances/features/auth/domain/enums/user_role.dart';
import 'package:orning_and_evening_remembrances/features/auth/domain/models/user_model.dart';
import 'package:orning_and_evening_remembrances/features/auth/domain/repositories/auth_repository.dart';
import 'package:orning_and_evening_remembrances/features/auth/presentation/cubit/auth_cubit.dart';
import 'package:orning_and_evening_remembrances/features/shift/shift_repository.dart';
import 'package:orning_and_evening_remembrances/features/shift/shift_screen.dart';

class _Auth implements AuthRepository {
  final UserModel user;
  _Auth(this.user);
  @override
  UserModel? get cachedUser => user;
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Repo extends ShiftRepository {
  @override
  Future<ShiftSummary> summary({String? day, String? shift, String? factory}) async => ShiftSummary.fromJson({
        'day': '2026-12-23', 'shift': 'shift1', 'from': '2026-12-23T05:30:00Z', 'to': '2026-12-23T13:30:00Z', 'now': true,
        'crew': null, 'worked': 4, 'opened': 6, 'finished': 2, 'stopped_now': 1, 'outside_minutes': 90, 'inside_minutes': 0,
        'partial': [
          {'id': 'a', 'code': 'EX04-001', 'title': 'صوت في الجيربوكس', 'machine': 'EX04', 'percent': 50, 'since': '2026-12-23T08:00:00Z'},
        ],
        'waiting': [
          {'id': 'b', 'code': 'CCV02-001', 'title': 'تهريب زيت', 'machine': 'CCV02', 'reason': 'making', 'since': '2026-12-23T08:00:00Z', 'outside': true, 'note': 'جلبة برونز'},
        ],
        'people': [
          {'name': 'فني لحام', 'specialty': 'welding', 'finished': 0, 'orders': 1, 'working_on': 'EX04-001'},
        ],
      });

  @override
  Future<List<ShiftNote>> notes(String day, String shift, String? factory) async => const [];
}

void main() {
  testWidgets('the shift page opens and says what waits and what runs in part', (tester) async {
    tester.view.physicalSize = const Size(1080, 3200);
    tester.view.devicePixelRatio = 2.6;
    addTearDown(tester.view.reset);
    final lead = UserModel(id: 'l', name: 'Lead', email: '', role: UserRole.maintenanceSupervisor);
    final auth = AuthCubit(_Auth(lead))..switchUser(lead);
    addTearDown(auth.close);
    await tester.pumpWidget(MultiBlocProvider(
      providers: [
        BlocProvider<AuthCubit>.value(value: auth),
        BlocProvider<FactoryScopeCubit>(create: (_) => FactoryScopeCubit()),
      ],
      child: MaterialApp(
        locale: const Locale('ar'),
        supportedLocales: const [Locale('ar'), Locale('en')],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        home: ShiftScreen(repository: _Repo()),
      ),
    ));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.text('الوردية الأولى'), findsOneWidget);
    expect(find.text('بتتصنع في المخرطة'), findsOneWidget);
    expect(find.textContaining('EX04 · صوت'), findsOneWidget);
    expect(find.text('4'), findsWidgets);
  });
}
