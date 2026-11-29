// lib/src/theme/app_colors.dart
import 'package:flutter/material.dart';

class AppColors {
  static const Color primaryOrange = Color(0xFFFF6B00);
  static const Color secondaryOrange = Color(0xFFFF8A00);
  static const Color lightOrange = Color(0xFFFFB067);
  static const Color pureWhite = Color(0xFFFFFFFF);
  static const Color softWhite = Color(0xFFF8F9FC);
  static const Color pureBlack = Color(0xFF000000);
  static const Color darkBackground = Color(0xFF101010);
  static const Color darkSurface = Color(0xFF1C1C1E);

  static const Color success = Color(0xFF2ECC71);
  static const Color warning = Color(0xFFF1C40F);
  static const Color error = Color(0xFFE74C3C);
  static const Color info = Color(0xFF3498DB);

  static const orangeGradient = LinearGradient(
    colors: [primaryOrange, secondaryOrange],
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
  );
}
