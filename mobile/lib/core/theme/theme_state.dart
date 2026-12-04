import 'package:equatable/equatable.dart';
import 'package:flutter/material.dart';
import '../design/cmms_colors.dart';

class ThemeState extends Equatable {
  final ThemeMode themeMode;

  /// Light theme is the default for CMMS-Cable.
  const ThemeState({this.themeMode = ThemeMode.light});

  bool get isDark => themeMode == ThemeMode.dark;

  Color get primaryColor =>
      isDark ? CmmsColors.dark.brand : CmmsColors.light.brand;

  Color get secondaryColor =>
      isDark ? CmmsColors.dark.accent : CmmsColors.light.accent;

  ThemeState copyWith({ThemeMode? themeMode}) {
    return ThemeState(themeMode: themeMode ?? this.themeMode);
  }

  @override
  List<Object?> get props => [themeMode];
}
