// Splash observes live auth/user state instead of using a fixed timer.
// It deliberately does NOT wait for the university catalog: the university id
// on the user document is enough to route, and the catalog loads lazily later.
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

    if (auth.hasError || userDoc.hasError) {
      return BrandedStartupScreen(
        message: 'Could not restore your session',
        error: auth.error ?? userDoc.error,
        onRetry: () {
          ref.invalidate(authUidProvider);
          ref.invalidate(currentUserDocProvider);
          setState(() => _navigated = null);
        },
      );
    }

    if (!auth.isLoading && !userDoc.isLoading) {
      final uid = auth.value;
      final universityId = _stringField(userDoc.value?.data(), 'universityId');
      final target = uid == null
          ? '/login'
          : (userDoc.value?.exists == true && universityId != null && universityId.isNotEmpty)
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
      backgroundColor: Color(0xFFFFF6EF),
      body: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            UniQalbiLogo(size: 92),
            SizedBox(height: 24),
            CircularProgressIndicator(color: Color(0xFFFF6B00)),
            SizedBox(height: 24),
            Text('UniQalbi', style: TextStyle(fontSize: 36, fontWeight: FontWeight.w800, color: Color(0xFFFF6B00))),
            SizedBox(height: 8),
            Text('A New Generation of Student Solutions', style: TextStyle(color: Color(0xFF7A5B4B))),
          ],
        ),
      ),
    );
  }
}

/// Firestore payloads can contain stale/malformed values; never cast them in a
/// startup widget. Missing or non-string ids simply mean "no university yet".
String? _stringField(Object? data, String key) {
  if (data is! Map) return null;
  final value = data[key];
  return value is String && value.isNotEmpty ? value : null;
}
