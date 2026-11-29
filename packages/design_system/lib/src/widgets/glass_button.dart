// lib/src/widgets/glass_button.dart
import 'package:flutter/material.dart';
import '../theme/app_colors.dart';

class GlassButton extends StatelessWidget {
  final String label;
  final VoidCallback? onPressed;
  final bool primary;
  final IconData? icon;
  const GlassButton({super.key, required this.label, this.onPressed, this.primary = true, this.icon});

  @override
  Widget build(BuildContext context) {
    return ElevatedButton.icon(
      onPressed: onPressed,
      icon: icon != null ? Icon(icon, size: 18) : const SizedBox.shrink(),
      label: Text(label),
      style: ElevatedButton.styleFrom(
        backgroundColor: primary ? AppColors.primaryOrange : Colors.transparent,
        foregroundColor: primary ? Colors.white : AppColors.primaryOrange,
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        elevation: primary ? 2 : 0,
      ),
    );
  }
}
