import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orning_and_evening_remembrances/core/config/support_config.dart';
import 'package:orning_and_evening_remembrances/core/errors/auth_exceptions.dart';
import 'package:orning_and_evening_remembrances/core/localization/locale_cubit.dart';
import 'package:orning_and_evening_remembrances/core/theme/app_theme.dart';
import 'package:orning_and_evening_remembrances/core/theme/theme_cubit.dart';
import 'package:orning_and_evening_remembrances/features/auth/domain/models/user_model.dart';
import 'package:orning_and_evening_remembrances/features/auth/domain/repositories/auth_repository.dart';
import 'package:orning_and_evening_remembrances/features/auth/presentation/cubit/auth_cubit.dart';
import 'package:orning_and_evening_remembrances/features/auth/presentation/screens/login_screen.dart';

class _FailingAuthRepo implements AuthRepository {
  final Exception error;
  String? signedInWith;
  _FailingAuthRepo([Exception? error]) : error = error ?? Exception('Invalid login credentials');

  @override
  UserModel? get cachedUser => null;
  @override
  Future<UserModel> signIn({required String email, required String password}) async {
    signedInWith = email;
    throw error;
  }
  @override
  Future<void> signOut() async {}
  @override
  Future<UserModel> getUserProfile(String userId) => throw UnimplementedError();
  @override
  Future<List<UserModel>> getUsersByRole(String role, {String? speciality}) async => [];
  @override
  List<UserModel> getLocalUsersByRole(String role, {String? speciality}) => [];
}

void main() {
  testWidgets('LoginScreen shows inline field errors and inline auth error banner',
      (tester) async {
    final authCubit = AuthCubit(_FailingAuthRepo());
    await tester.pumpWidget(
      MultiBlocProvider(
        providers: [
          BlocProvider<ThemeCubit>(create: (_) => ThemeCubit()),
          BlocProvider<LocaleCubit>(create: (_) => LocaleCubit()),
          BlocProvider<AuthCubit>.value(value: authCubit),
        ],
        child: MaterialApp(
          locale: const Locale('ar'),
          supportedLocales: const [Locale('ar'), Locale('en')],
          localizationsDelegates: const [
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          theme: AppTheme.build(Brightness.light, const Locale('ar')),
          home: const LoginScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Keep protected key
    expect(find.byKey(const Key('c_login_contact_admin')), findsOneWidget);

    // 1. Submit empty -> inline validation error
    await tester.tap(find.byKey(const Key('login_submit_btn')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('login_error_banner')), findsNothing);

    // 2. Submit valid format -> failing repo emits AuthError -> inline error banner
    await tester.tap(find.byKey(const Key('login_mode_toggle')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const Key('login_email_field')),
      'operator@test.local',
    );
    await tester.enterText(
      find.byKey(const Key('login_password_field')),
      'wrongpass',
    );
    await tester.tap(find.byKey(const Key('login_submit_btn')));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('login_error_banner')), findsOneWidget);
  });

  Future<_FailingAuthRepo> pumpLogin(WidgetTester tester) async {
    final repo = _FailingAuthRepo();
    await tester.pumpWidget(
      MultiBlocProvider(
        providers: [
          BlocProvider<ThemeCubit>(create: (_) => ThemeCubit()),
          BlocProvider<LocaleCubit>(create: (_) => LocaleCubit()),
          BlocProvider<AuthCubit>.value(value: AuthCubit(repo)),
        ],
        child: MaterialApp(theme: AppTheme.build(Brightness.light, const Locale('ar')), home: const LoginScreen()),
      ),
    );
    await tester.pumpAndSettle();
    return repo;
  }

  TextField identity(WidgetTester tester) => tester.widget<TextField>(find.descendant(of: find.byKey(const Key('login_email_field')), matching: find.byType(TextField)));

  testWidgets('the code is asked with a number pad, four digits, Arabic ones too', (tester) async {
    final repo = await pumpLogin(tester);
    expect(identity(tester).keyboardType, TextInputType.number);
    await tester.enterText(find.byKey(const Key('login_email_field')), '٠٠٥٧');
    expect(identity(tester).controller!.text, '0057');
    await tester.enterText(find.byKey(const Key('login_email_field')), 'a12-3456');
    expect(identity(tester).controller!.text, '1234');
    await tester.enterText(find.byKey(const Key('login_password_field')), 'wrongpass');
    await tester.tap(find.byKey(const Key('login_submit_btn')));
    await tester.pumpAndSettle();
    expect(repo.signedInWith, '1234');
  });

  testWidgets('an account with an e-mail can still sign in', (tester) async {
    final repo = await pumpLogin(tester);
    await tester.tap(find.byKey(const Key('login_mode_toggle')));
    await tester.pumpAndSettle();
    expect(identity(tester).keyboardType, TextInputType.emailAddress);
    await tester.enterText(find.byKey(const Key('login_email_field')), 'boss@test.local');
    await tester.enterText(find.byKey(const Key('login_password_field')), 'wrongpass');
    await tester.tap(find.byKey(const Key('login_submit_btn')));
    await tester.pumpAndSettle();
    expect(repo.signedInWith, 'boss@test.local');
  });

  test('the lock is read from the answer of the sign-in service', () {
    final lock = AccountLockedException.parse('LOGIN_LOCKED:12:5 الحساب اتقفل')!;
    expect((lock.minutes, lock.tries), (12, 5));
    expect(AccountLockedException.parse('Invalid login credentials'), isNull);
    final mail = Uri.decodeComponent(buildAdminMailto('a@b.c', note: 'كود الموظف: 830').toString());
    expect(mail, contains('كود الموظف: 830'));
  });

  testWidgets('a locked account pops up and leads to the system admin', (tester) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final authCubit = AuthCubit(_FailingAuthRepo(const AccountLockedException(minutes: 15, tries: 5)));
    await tester.pumpWidget(
      MultiBlocProvider(
        providers: [
          BlocProvider<ThemeCubit>(create: (_) => ThemeCubit()),
          BlocProvider<LocaleCubit>(create: (_) => LocaleCubit()),
          BlocProvider<AuthCubit>.value(value: authCubit),
        ],
        child: MaterialApp(theme: AppTheme.build(Brightness.light, const Locale('ar')), home: const LoginScreen()),
      ),
    );
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('login_email_field')), '830');
    await tester.enterText(find.byKey(const Key('login_password_field')), 'wrongpass');
    await tester.ensureVisible(find.byKey(const Key('login_submit_btn')));
    await tester.tap(find.byKey(const Key('login_submit_btn')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('account_locked_dialog')), findsOneWidget);
    expect(find.textContaining('15'), findsWidgets);

    await tester.ensureVisible(find.byKey(const Key('locked_contact_admin')));
    await tester.tap(find.byKey(const Key('locked_contact_admin')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('account_locked_dialog')), findsNothing);
    // The form opens with the code already in it, and the code stays as typed.
    expect(find.descendant(of: find.byKey(const Key('contact_login')), matching: find.text('830')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
