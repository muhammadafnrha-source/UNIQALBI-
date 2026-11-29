// Splash observes live auth/user state instead of using a fixed timer.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:uniqalbi_design_system/design_system.dart';

import '../university/university_providers.dart';

class SplashScreen extends ConsumerStatefulWidget {
  const SplashScreen({super.key});

  @override
  ConsumerState<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends ConsumerState<SplashScreen> {
  String? _navigated;

  @override
  Widget build(BuildContext context) {
    final auth = ref.watch(authUidProvider);
    final userDoc = ref.watch(currentUserDocProvider);
    final university = ref.watch(selectedUniversityProvider);

    if (auth.hasError || userDoc.hasError || university.hasError) {
      return Scaffold(
        body: Center(
          child: ErrorState(
            message: 'Could not restore your session: ${auth.error ?? userDoc.error ?? university.error}',
            onRetry: () {
              ref.invalidate(authUidProvider);
              ref.invalidate(currentUserDocProvider);
              setState(() => _navigated = null);
            },
          ),
        ),
      );
    }

    if (!auth.isLoading && !userDoc.isLoading && !university.isLoading) {
      final uid = auth.value;
      final target = uid == null
          ? '/login'
          : (userDoc.value?.exists == true && university.value != null)
              ? '/home'
              : '/universities';
      if (_navigated != target) {
        _navigated = target;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted && _navigated == target) context.go(target);
        });
      }
    }

    return const Scaffold(
      body: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            CircularProgressIndicator(color: Color(0xFFFF6B00)),
            SizedBox(height: 24),
            Text('UniQalbi', style: TextStyle(fontSize: 36, fontWeight: FontWeight.w800, color: Color(0xFFFF6B00))),
            SizedBox(height: 8),
            Text('A New Generation of Student Solutions', style: TextStyle(color: Colors.grey)),
          ],
        ),
      ),
    );
  }
}
