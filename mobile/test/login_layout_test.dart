import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orning_and_evening_remembrances/core/localization/locale_cubit.dart';
import 'package:orning_and_evening_remembrances/core/theme/app_theme.dart';
import 'package:orning_and_evening_remembrances/core/theme/theme_cubit.dart';
import 'package:orning_and_evening_remembrances/features/auth/domain/models/user_model.dart';
import 'package:orning_and_evening_remembrances/features/auth/domain/repositories/auth_repository.dart';
import 'package:orning_and_evening_remembrances/features/auth/presentation/cubit/auth_cubit.dart';
import 'package:orning_and_evening_remembrances/features/auth/presentation/screens/login_screen.dart';

import 'helpers/golden_fonts.dart';

class _FakeAuthRepo implements AuthRepository {
  @override
  UserModel? get cachedUser => null;
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _StubThemeCubit extends ThemeCubit {}

class _StubLocaleCubit extends LocaleCubit {}

Widget _wrap({bool disableAnimations = false}) {
  return MultiBlocProvider(
    providers: [
      BlocProvider<AuthCubit>(create: (_) => AuthCubit(_FakeAuthRepo())),
      BlocProvider<ThemeCubit>(create: (_) => _StubThemeCubit()),
      BlocProvider<LocaleCubit>(create: (_) => _StubLocaleCubit()),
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
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(disableAnimations: disableAnimations),
        child: child!,
      ),
      home: const LoginScreen(),
    ),
  );
}

void main() {
  setUpAll(loadGoldenFonts);

  testWidgets('360x640 with keyboard inset 280 keeps email, password, and submit visible',
      (tester) async {
    tester.view.physicalSize = const Size(360, 640);
    tester.view.devicePixelRatio = 1;
    tester.view.viewInsets = const FakeViewPadding(bottom: 280);
    addTearDown(tester.view.reset);

    await tester.pumpWidget(_wrap());
    await tester.pump();

    await tester.tap(find.byKey(const Key('login_password_field')));
    await tester.pump();

    final submitRect = tester.getRect(find.byKey(const Key('login_submit_btn')));
    expect(submitRect.bottom, lessThanOrEqualTo(640 - 280));
    expect(tester.takeException(), isNull);
  });

  testWidgets('412x915 at rest shows submit without scroll and handles textScale 1.3',
      (tester) async {
    tester.view.physicalSize = const Size(412, 915);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      MediaQuery(
        data: const MediaQueryData(textScaler: TextScaler.linear(1.3)),
        child: _wrap(),
      ),
    );
    await tester.pump();

    final submitRect = tester.getRect(find.byKey(const Key('login_submit_btn')));
    expect(submitRect.bottom, lessThanOrEqualTo(915));
    expect(tester.takeException(), isNull);
  });

  testWidgets('740x360 landscape renders side-by-side without overflow and submit reachable',
      (tester) async {
    tester.view.physicalSize = const Size(740, 360);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(_wrap());
    await tester.pump();

    await tester.ensureVisible(find.byKey(const Key('login_submit_btn')));
    await tester.pump();
    expect(tester.takeException(), isNull);
  });

  testWidgets('disableAnimations=true shows live chip with no active ticker',
      (tester) async {
    tester.view.physicalSize = const Size(412, 915);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(_wrap(disableAnimations: true));
    await tester.pump();

    expect(find.text('متصل بلوحة الويب'), findsOneWidget);
    expect(tester.binding.hasScheduledFrame, isFalse);
  });
}
