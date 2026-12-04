import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:orning_and_evening_remembrances/core/design/cmms_colors.dart';
import 'package:orning_and_evening_remembrances/core/theme/app_theme.dart';
import 'package:orning_and_evening_remembrances/core/theme/theme_cubit.dart';

void main() {
  late Directory tempDir;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('cmms_theme_test_');
    Hive.init(tempDir.path);
    await Hive.openBox('settings_box');
  });

  tearDown(() async {
    await Hive.close();
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });

  group('ThemeCubit & AppTheme', () {
    test('defaults to ThemeMode.light when no preference is stored', () {
      final cubit = ThemeCubit();
      expect(cubit.state.themeMode, ThemeMode.light);
      expect(cubit.state.isDark, isFalse);
      cubit.close();
    });

    test('toggleTheme and setThemeMode persist across restarts', () {
      final c1 = ThemeCubit();
      c1.toggleTheme();
      expect(c1.state.themeMode, ThemeMode.dark);
      c1.close();

      final c2 = ThemeCubit();
      expect(c2.state.themeMode, ThemeMode.dark);
      c2.setThemeMode(ThemeMode.system);
      expect(c2.state.themeMode, ThemeMode.system);
      c2.close();

      final c3 = ThemeCubit();
      expect(c3.state.themeMode, ThemeMode.system);
      c3.close();
    });

    test('AppTheme.build provides CmmsColors extension and locale font', () {
      final lightAr = AppTheme.build(Brightness.light, const Locale('ar'));
      final darkEn = AppTheme.build(Brightness.dark, const Locale('en'));

      expect(lightAr.extension<CmmsColors>(), CmmsColors.light);
      expect(darkEn.extension<CmmsColors>(), CmmsColors.dark);
      expect(lightAr.textTheme.bodyMedium?.fontFamily, 'Cairo');
      expect(darkEn.textTheme.bodyMedium?.fontFamily, 'Inter');
      expect(lightAr.brightness, Brightness.light);
      expect(darkEn.brightness, Brightness.dark);
    });
  });
}
