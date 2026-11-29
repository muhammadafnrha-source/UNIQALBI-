// lib/src/responsive/breakpoints.dart
import 'package:flutter/material.dart';

class Breakpoints {
  static bool isMobile(BuildContext c) => MediaQuery.of(c).size.width < 600;
  static bool isTablet(BuildContext c) => MediaQuery.of(c).size.width >= 600 && MediaQuery.of(c).size.width < 900;
  static bool isDesktop(BuildContext c) => MediaQuery.of(c).size.width >= 900;
}
