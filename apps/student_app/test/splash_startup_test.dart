import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:uniqalbi_student_app/features/splash/splash_screen.dart';
import 'package:uniqalbi_student_app/features/university/university_providers.dart';

Widget _harness(Stream<String?> auth) {
  final router = GoRouter(
    initialLocation: '/splash',
    routes: [
      GoRoute(path: '/splash', builder: (_, __) => const SplashScreen()),
      GoRoute(
        path: '/login',
        builder: (_, __) => const Scaffold(body: Center(child: Text('LOGIN ROUTE'))),
      ),
      GoRoute(
        path: '/universities',
        builder: (_, __) => const Scaffold(body: Center(child: Text('UNIVERSITIES ROUTE'))),
      ),
      GoRoute(
        path: '/home',
        builder: (_, __) => const Scaffold(body: Center(child: Text('HOME ROUTE'))),
      ),
    ],
  );
  return ProviderScope(
    overrides: [
      authUidProvider.overrideWith((ref) => auth),
      currentUserDocProvider.overrideWith(
        (ref) => Stream<DocumentSnapshot<Map<String, dynamic>>?>.value(null),
      ),
    ],
    child: MaterialApp.router(routerConfig: router),
  );
}

void main() {
  testWidgets('Splash routes to login when auth/user data is absent', (tester) async {
    await tester.pumpWidget(_harness(Stream.value(null)));
    await tester.pumpAndSettle();

    expect(find.text('LOGIN ROUTE'), findsOneWidget);
  });

  testWidgets('Splash routes to university selection when the user doc is absent',
      (tester) async {
    await tester.pumpWidget(_harness(Stream.value('uid-1')));
    await tester.pumpAndSettle();

    expect(find.text('UNIVERSITIES ROUTE'), findsOneWidget);
  });
}
