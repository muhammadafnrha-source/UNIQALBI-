// apps/student_app/lib/features/splash/splash_screen.dart
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

class SplashScreen extends StatefulWidget {
  const SplashScreen({super.key});
  @override
  State<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends State<SplashScreen> {
  @override
  void initState() {
    super.initState();
    Future.delayed(const Duration(seconds: 2), () {
      if (mounted) context.go('/login');
    });
  }

  @override
  Widget build(BuildContext context) {
    return const Scaffold(
      body: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text('UniQalbi', style: TextStyle(fontSize: 36, fontWeight: FontWeight.w800, color: Color(0xFFFF6B00))),
            SizedBox(height: 8),
            Text('A New Generation of Student Solutions', style: TextStyle(color: Colors.grey)),
          ],
        ),
      ),
    );
  }
}
