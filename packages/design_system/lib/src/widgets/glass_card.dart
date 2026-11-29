// lib/src/widgets/glass_card.dart
import 'dart:ui';
import 'package:flutter/material.dart';
import '../theme/app_colors.dart';

class GlassCard extends StatelessWidget {
  final Widget child;
  final EdgeInsets padding;
  final double radius;
  final bool reducedEffects;
  const GlassCard({super.key, required this.child, this.padding = const EdgeInsets.all(16), this.radius = 20, this.reducedEffects = false});

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bg = isDark ? AppColors.darkSurface : AppColors.pureWhite;
    final widget = Container(
      padding: padding,
      decoration: BoxDecoration(
        color: bg.withOpacity(reducedEffects ? 0.95 : 0.55),
        borderRadius: BorderRadius.circular(radius),
        border: Border.all(color: (isDark ? Colors.white : Colors.black).withOpacity(0.08)),
        boxShadow: [BoxShadow(color: Colors.black.withOpacity(0.06), blurRadius: 16, offset: const Offset(0, 6))],
      ),
      child: child,
    );
    if (reducedEffects) return widget;
    return ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: BackdropFilter(filter: ImageFilter.blur(sigmaX: 14, sigmaY: 14), child: widget),
    );
  }
}
