import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orning_and_evening_remembrances/core/localization/locale_cubit.dart';
import 'package:orning_and_evening_remembrances/core/theme/app_theme.dart';
import 'package:orning_and_evening_remembrances/core/theme/theme_cubit.dart';
import 'package:orning_and_evening_remembrances/core/theme/theme_state.dart';
import 'package:orning_and_evening_remembrances/features/assets/domain/enums/department_type.dart';
import 'package:orning_and_evening_remembrances/features/auth/domain/enums/user_role.dart';
import 'package:orning_and_evening_remembrances/features/auth/domain/models/user_model.dart';
import 'package:orning_and_evening_remembrances/features/auth/domain/repositories/auth_repository.dart';
import 'package:orning_and_evening_remembrances/features/auth/presentation/cubit/auth_cubit.dart';
import 'package:orning_and_evening_remembrances/features/auth/presentation/cubit/auth_state.dart';
import 'package:orning_and_evening_remembrances/features/auth/presentation/screens/settings_screen.dart';

class _FakeAuthRepo implements AuthRepository {
  @override
  UserModel? get cachedUser => null;
  @override
  Future<UserModel> signIn({required String email, required String password}) =>
      throw UnimplementedError();
  @override
  Future<void> signOut() async {}
  @override
  Future<UserModel> getUserProfile(String userId) => throw UnimplementedError();
  @override
  Future<List<UserModel>> getUsersByRole(String role, {String? speciality}) async => [];
  @override
  List<UserModel> getLocalUsersByRole(String role, {String? speciality}) => [];
}

class _StubAuthCubit extends AuthCubit {
  _StubAuthCubit(UserModel user) : super(_FakeAuthRepo()) {
    emit(Authenticated(user));
  }
}

void main() {
  testWidgets('SettingsScreen has System/Light/Dark theme selector (default Light) and updates ThemeCubit',
      (tester) async {
    final themeCubit = ThemeCubit();
    final localeCubit = LocaleCubit();
    const user = UserModel(
      id: 'sup-1',
      name: 'Eng. Mostafa',
      email: 'supervisor@test.local',
      role: UserRole.maintenanceSupervisor,
      department: DepartmentType.drawing,
    );

    await tester.pumpWidget(
      MultiBlocProvider(
        providers: [
          BlocProvider<ThemeCubit>.value(value: themeCubit),
          BlocProvider<LocaleCubit>.value(value: localeCubit),
          BlocProvider<AuthCubit>(create: (_) => _StubAuthCubit(user)),
        ],
        child: BlocBuilder<LocaleCubit, Locale>(
          builder: (context, locale) => BlocBuilder<ThemeCubit, ThemeState>(
            builder: (context, themeState) => MaterialApp(
              locale: locale,
              supportedLocales: const [Locale('ar'), Locale('en')],
              localizationsDelegates: const [
                GlobalMaterialLocalizations.delegate,
                GlobalWidgetsLocalizations.delegate,
                GlobalCupertinoLocalizations.delegate,
              ],
              theme: AppTheme.build(Brightness.light, locale),
              darkTheme: AppTheme.build(Brightness.dark, locale),
              themeMode: themeState.themeMode,
              home: const SettingsScreen(),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(themeCubit.state.themeMode, ThemeMode.light);
    expect(find.byKey(const Key('settings_theme_system')), findsOneWidget);
    expect(find.byKey(const Key('settings_theme_light')), findsOneWidget);
    expect(find.byKey(const Key('settings_theme_dark')), findsOneWidget);
    expect(find.textContaining('مهندس صيانة'), findsOneWidget);

    await tester.tap(find.byKey(const Key('settings_theme_dark')));
    await tester.pumpAndSettle();
    expect(themeCubit.state.themeMode, ThemeMode.dark);

    await tester.tap(find.byKey(const Key('settings_theme_system')));
    await tester.pumpAndSettle();
    expect(themeCubit.state.themeMode, ThemeMode.system);

    await tester.tap(find.byKey(const Key('settings_theme_light')));
    await tester.pumpAndSettle();
    expect(themeCubit.state.themeMode, ThemeMode.light);
  });
}
