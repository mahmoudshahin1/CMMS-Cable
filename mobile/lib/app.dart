import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_localizations/flutter_localizations.dart';

import 'core/design/cmms_colors.dart';
import 'core/di/service_locator.dart';
import 'core/localization/locale_cubit.dart';
import 'core/localization/app_strings.dart';
import 'core/scope/department_scope_cubit.dart';
import 'core/theme/theme_cubit.dart';
import 'core/theme/theme_state.dart';
import 'core/theme/app_theme.dart';
import 'core/navigation/main_navigation_shell.dart';
import 'core/sync/manager/sync_manager.dart';

import 'features/assets/presentation/cubit/machine_cubit.dart';
import 'features/downtime/presentation/cubit/downtime_cubit.dart';
import 'features/work_orders/presentation/cubit/work_order_cubit.dart';
import 'features/analytics/presentation/cubit/analytics_cubit.dart';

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
        BlocProvider<MachineCubit>(
          create: (_) => getIt<MachineCubit>()..loadMachines(),
        ),
        BlocProvider<DowntimeCubit>(
          create: (_) => getIt<DowntimeCubit>()..loadDowntimeLogs(),
        ),
        BlocProvider<WorkOrderCubit>(
          create: (_) => getIt<WorkOrderCubit>()..loadWorkOrders(),
        ),
        BlocProvider<AnalyticsCubit>(
          create: (context) => AnalyticsCubit(
            machineCubit: context.read<MachineCubit>(),
            downtimeCubit: context.read<DowntimeCubit>(),
            workOrderCubit: context.read<WorkOrderCubit>(),
          ),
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
                    child: child ?? const SizedBox.shrink(),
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
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && mounted) {
      context.read<AuthCubit>().validateSession();
    }
  }

  @override
  Widget build(BuildContext context) {
    return BlocConsumer<AuthCubit, AuthState>(
      listenWhen: (previous, current) =>
          previous is Authenticated && current is! Authenticated,
      listener: (context, state) {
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
          return const MainNavigationShell();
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
