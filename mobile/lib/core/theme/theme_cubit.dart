import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:hive/hive.dart';
import 'theme_state.dart';

class ThemeCubit extends Cubit<ThemeState> {
  static const String _boxName = 'settings_box';
  static const String _modeKey = 'theme_mode';
  static const String _legacyThemeKey = 'is_dark_mode';

  ThemeCubit() : super(const ThemeState()) {
    _loadSettings();
  }

  void _loadSettings() {
    try {
      if (Hive.isBoxOpen(_boxName)) {
        final box = Hive.box(_boxName);
        final rawMode = box.get(_modeKey) as String?;
        if (rawMode != null) {
          emit(ThemeState(themeMode: _parseMode(rawMode)));
          return;
        }
        final legacyDark = box.get(_legacyThemeKey);
        if (legacyDark is bool) {
          emit(
            ThemeState(
              themeMode: legacyDark ? ThemeMode.dark : ThemeMode.light,
            ),
          );
        }
      }
    } catch (_) {
      emit(const ThemeState());
    }
  }

  static ThemeMode _parseMode(String value) {
    switch (value) {
      case 'dark':
        return ThemeMode.dark;
      case 'system':
        return ThemeMode.system;
      case 'light':
      default:
        return ThemeMode.light;
    }
  }

  void toggleTheme() {
    final newMode = state.isDark ? ThemeMode.light : ThemeMode.dark;
    emit(state.copyWith(themeMode: newMode));
    _saveTheme(newMode);
  }

  void setThemeMode(ThemeMode mode) {
    emit(state.copyWith(themeMode: mode));
    _saveTheme(mode);
  }

  void _saveTheme(ThemeMode mode) {
    try {
      if (Hive.isBoxOpen(_boxName)) {
        final box = Hive.box(_boxName);
        box.put(_modeKey, mode.name);
        box.put(_legacyThemeKey, mode == ThemeMode.dark);
      }
    } catch (_) {}
  }
}
