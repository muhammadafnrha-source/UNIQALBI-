// lib/src/theme/app_theme.dart
import 'package:flutter/material.dart';
import 'app_colors.dart';

class AppTheme {
  static ThemeData light({bool reducedEffects = false}) {
    final base = ThemeData(
      useMaterial3: true,
      colorScheme: ColorScheme.fromSeed(seedColor: AppColors.primaryOrange, brightness: Brightness.light),
      scaffoldBackgroundColor: AppColors.softWhite,
      fontFamily: 'Inter',
    );
    return base.copyWith(
      appBarTheme: const AppBarTheme(
        backgroundColor: Colors.transparent,
        elevation: 0,
        foregroundColor: AppColors.pureBlack,
      ),
      cardTheme: CardThemeData(
        color: AppColors.pureWhite.withOpacity(reducedEffects ? 1 : 0.7),
        elevation: 0,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      ),
    );
  }

  static ThemeData dark({bool reducedEffects = false}) {
    final base = ThemeData(
      useMaterial3: true,
      colorScheme: ColorScheme.fromSeed(seedColor: AppColors.primaryOrange, brightness: Brightness.dark),
      scaffoldBackgroundColor: AppColors.darkBackground,
      fontFamily: 'Inter',
    );
    return base.copyWith(
      appBarTheme: const AppBarTheme(
        backgroundColor: Colors.transparent,
        elevation: 0,
        foregroundColor: AppColors.pureWhite,
      ),
      cardTheme: CardThemeData(
        color: AppColors.darkSurface.withOpacity(reducedEffects ? 1 : 0.7),
        elevation: 0,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      ),
    );
  }
}
