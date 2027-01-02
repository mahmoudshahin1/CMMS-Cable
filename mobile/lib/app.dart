import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_localizations/flutter_localizations.dart';

import 'core/auth/shift_session.dart';
import 'core/config/app_config.dart';
import 'core/design/cmms_colors.dart';
import 'core/di/service_locator.dart';
import 'core/localization/locale_cubit.dart';
import 'core/localization/app_strings.dart';
import 'core/scope/department_scope_cubit.dart';
import 'core/scope/factory_scope_cubit.dart';
import 'core/theme/theme_cubit.dart';
import 'core/theme/theme_state.dart';
import 'core/theme/app_theme.dart';
import 'core/navigation/main_navigation_shell.dart';
import 'core/sync/manager/sync_manager.dart';
import 'core/sync/presentation/refusal_listener.dart';

import 'features/assets/presentation/cubit/machine_cubit.dart';
import 'features/flows/flow_repository.dart';
import 'features/flows/my_answers_screen.dart';
import 'features/notifications/notification_center.dart';
import 'features/notifications/notification_popups.dart';
import 'features/notifications/open_order.dart';
import 'features/notifications/phone_watch.dart';
import 'features/update/update_notice.dart';
import 'features/downtime/presentation/cubit/downtime_cubit.dart';
import 'features/work_orders/presentation/cubit/work_order_cubit.dart';

import 'features/auth/domain/repositories/auth_repository.dart';
import 'features/auth/presentation/cubit/auth_cubit.dart';
import 'features/auth/presentation/cubit/auth_state.dart';
import 'features/auth/presentation/screens/force_change_password_screen.dart';
import 'features/auth/presentation/screens/login_screen.dart';

/// Global navigator key allowing screens/dialogs to pop back to root on logout.
final GlobalKey<NavigatorState> appNavigatorKey = GlobalKey<NavigatorState>();

/// Root application widget.
///
/// Sets up the global [MultiBlocProvider] tree, locale switching,
/// theme switching, and an [_AuthGate] that routes between
/// [LoginScreen] and [MainNavigationShell] based on auth state.
class CableCmmsApp extends StatelessWidget {
  const CableCmmsApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MultiBlocProvider(
      providers: [
        BlocProvider<AuthCubit>(
          create: (_) => AuthCubit(
            getIt<AuthRepository>(),
            syncManager: getIt<SyncManager>(),
          ),
        ),
        BlocProvider<LocaleCubit>(create: (_) => LocaleCubit()),
        BlocProvider<ThemeCubit>(create: (_) => ThemeCubit()),
        BlocProvider<DepartmentScopeCubit>(create: (_) => DepartmentScopeCubit()),
        BlocProvider<FactoryScopeCubit>(create: (_) => FactoryScopeCubit()),
        BlocProvider<MachineCubit>(
          create: (_) => getIt<MachineCubit>()..loadMachines(),
        ),
        BlocProvider<DowntimeCubit>(
          create: (_) => getIt<DowntimeCubit>()..loadDowntimeLogs(),
        ),
        BlocProvider<WorkOrderCubit>(
          create: (_) => getIt<WorkOrderCubit>()..loadWorkOrders(),
        ),
      ],
      child: BlocBuilder<LocaleCubit, Locale>(
        builder: (context, locale) {
          return BlocBuilder<ThemeCubit, ThemeState>(
            builder: (context, themeState) {
              return MaterialApp(
                navigatorKey: appNavigatorKey,
                title: 'Energya Cable Maintenance',
                debugShowCheckedModeBanner: false,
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
                builder: (context, child) {
                  final isDark = Theme.of(context).brightness == Brightness.dark;
                  final overlayStyle = SystemUiOverlayStyle(
                    statusBarColor: Colors.transparent,
                    statusBarIconBrightness:
                        isDark ? Brightness.light : Brightness.dark,
                    statusBarBrightness:
                        isDark ? Brightness.dark : Brightness.light,
                  );
                  return AnnotatedRegion<SystemUiOverlayStyle>(
                    value: overlayStyle,
                    child: UpdateNotice(child: child ?? const SizedBox.shrink()),
                  );
                },
                home: const _AuthGate(),
              );
            },
          );
        },
      ),
    );
  }
}

/// Routes between [LoginScreen] and [MainNavigationShell] based on
/// the current [AuthState], and re-validates session on app resume.
class _AuthGate extends StatefulWidget {
  const _AuthGate();

  @override
  State<_AuthGate> createState() => _AuthGateState();
}

class _AuthGateState extends State<_AuthGate> with WidgetsBindingObserver {
  Timer? _shiftTimer;
  bool _warningOpen = false;
  bool _checkingShift = false;
  DateTime? _warnedFor;
  DateTime? _signOutNotBefore;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    NotificationCenter.instance.onFresh = (fresh) => NotificationPopups.show(appNavigatorKey, fresh);
    NotificationCenter.instance.addListener(_questionsChanged);
    PhoneWatch.instance.onOpen = (workOrderId, notificationId) {
      final at = appNavigatorKey.currentContext;
      if (at == null || at.read<AuthCubit>().state is! Authenticated) {
        // Still starting up: opened once the person is signed in.
        PhoneWatch.instance.hold(workOrderId, notificationId);
        return;
      }
      NotificationPopups.drop(notificationId);
      if (notificationId != null) NotificationCenter.instance.markRead([notificationId]);
      final item = NotificationCenter.instance.items.where((n) => n.id == notificationId).firstOrNull;
      if (item != null) {
        openNotification(at, item);
      } else if (workOrderId.isNotEmpty) {
        openNotifiedOrder(at, workOrderId);
      } else {
        // Not loaded yet, and about no order: most likely a question.
        Navigator.of(at).push(MaterialPageRoute<void>(builder: (_) => const MyAnswersScreen()));
      }
    };
    PhoneWatch.instance.listen();
    _shiftTimer = Timer.periodic(const Duration(seconds: 15), (_) => _checkShift());
  }

  String _questions = '';
  void _questionsChanged() {
    final now = NotificationCenter.instance.openQuestions;
    if (now == _questions) return;
    _questions = now;
    if (NotificationCenter.instance.active) MyAnswers.instance.tryRefresh();
  }

  @override
  void dispose() {
    NotificationCenter.instance.removeListener(_questionsChanged);
    _shiftTimer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  Future<void> _checkShift() async {
    if (!mounted || _checkingShift) return;
    final authCubit = context.read<AuthCubit>();
    if (authCubit.state is! Authenticated) return;
    PhoneWatch.instance.retry();
    final end = ShiftSession.instance.endsAt();
    if (end == null) return;
    final now = DateTime.now();
    final left = end.difference(now);
    if (left > ShiftSession.warning) return;
    _checkingShift = true;
    try {
      // With the server out of reach nobody is signed out; warn again later.
      if (left <= Duration.zero && !await authCubit.canReachServer()) {
        _warnedFor = null;
        return;
      }
      if (!mounted) return;
      if (_warnedFor != end) {
        _warnedFor = end;
        final soonest = now.add(ShiftSession.warning);
        // At least a minute's notice, also when the server answers late.
        _signOutNotBefore = left > Duration.zero ? end : soonest;
        _warnShiftChange();
        return;
      }
      if (now.isBefore(_signOutNotBefore ?? end)) return;
      _closeWarning();
      await authCubit.endShiftIfOver(isArabic: context.isArabic);
    } finally {
      _checkingShift = false;
    }
  }

  void _closeWarning() {
    if (!_warningOpen) return;
    _warningOpen = false;
    final nav = appNavigatorKey.currentState;
    if (nav != null && nav.canPop()) nav.pop();
  }

  void _warnShiftChange() {
    final navContext = appNavigatorKey.currentContext;
    if (navContext == null || _warningOpen) return;
    _warningOpen = true;
    showDialog<void>(
      context: navContext,
      builder: (dialogCtx) {
        final isArabic = dialogCtx.isArabic;
        return AlertDialog(
          key: const Key('shift_change_warning'),
          title: Text(isArabic ? 'الوردية بتتغير' : 'The shift is changing'),
          content: Text(isArabic
              ? 'خلّص اللي في إيدك. هيتم تسجيل خروجك خلال دقيقة، وتسجّل الدخول من جديد.'
              : 'Finish what you are doing. You will be signed out within a minute, then sign in again.'),
          actions: [
            FilledButton(
              onPressed: () => Navigator.of(dialogCtx).pop(),
              child: Text(isArabic ? 'تمام' : 'OK'),
            ),
          ],
        );
      },
    ).whenComplete(() => _warningOpen = false);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && mounted) {
      unawaited(AppConfig.instance.refreshAgain());
      _checkShift();
      context.read<AuthCubit>().validateSession();
      NotificationCenter.instance.refresh();
      MyAnswers.instance.tryRefresh();
      NotificationPopups.flush(appNavigatorKey);
      PhoneWatch.instance.retry();
    }
  }

  @override
  Widget build(BuildContext context) {
    return BlocConsumer<AuthCubit, AuthState>(
      listenWhen: (previous, current) =>
          (previous is Authenticated && current is! Authenticated) ||
          (previous is! Authenticated && current is Authenticated),
      listener: (context, state) {
        if (state is Authenticated) {
          NotificationCenter.instance.start(state.user.id);
          MyAnswers.instance.tryRefresh();
          PhoneWatch.instance.start(isArabic: context.isArabic);
          WidgetsBinding.instance.addPostFrameCallback((_) => PhoneWatch.instance.takeInitialOrder());
          final factoryScope =
              FactoryScopeCubit.maybeOf(context, listen: false);
          factoryScope?.syncWithUser(state.user);
          final code = factoryScope?.state;
          context.read<MachineCubit>().filterByFactory(
                code == FactoryScopeCubit.allFactories ? null : code,
              );
          return;
        }
        NotificationCenter.instance.stop();
        MyAnswers.instance.clear();
        NotificationPopups.clear();
        PhoneWatch.instance.stop();
        // Pop all pushed routes (SettingsScreen, dialogs, etc.) so user
        // lands directly on the LoginScreen root.
        appNavigatorKey.currentState?.popUntil((route) => route.isFirst);
      },
      buildWhen: (previous, current) {
        // Rebuild only when entering or leaving Authenticated state,
        // or transitioning away from initial startup.
        // Keeps LoginScreen mounted during AuthLoading and AuthError.
        if (current is Authenticated || previous is Authenticated) {
          return true;
        }
        if (previous is AuthInitial) {
          return true;
        }
        return false;
      },
      builder: (context, state) {
        if (state is Authenticated) {
          if (state.user.mustChangePassword) {
            return const ForceChangePasswordScreen();
          }
          return const RefusalListener(child: MainNavigationShell());
        }

        if (state is AuthInitial) {
          final colors = CmmsColors.of(context);
          return Scaffold(
            backgroundColor: colors.bg,
            body: Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  CircularProgressIndicator(
                    color: colors.brand,
                    strokeWidth: 3,
                  ),
                  const SizedBox(height: 20),
                  Text(
                    context.tr('checking_session'),
                    style: TextStyle(
                      fontFamily: 'Cairo',
                      fontSize: 14,
                      color: colors.inkMuted,
                    ),
                  ),
                ],
              ),
            ),
          );
        }

        // AuthLoading, AuthError, and Unauthenticated all remain on LoginScreen
        return const LoginScreen();
      },
    );
  }
}
