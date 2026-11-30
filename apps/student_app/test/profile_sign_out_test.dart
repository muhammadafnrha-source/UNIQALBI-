import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:uniqalbi_student_app/features/profile/profile_screen.dart';
import 'package:uniqalbi_student_app/features/university/university_providers.dart';

class FakeAuthActions implements ProfileAuthActions {
  int calls = 0;

  @override
  Future<void> signOut() async {
    calls++;
  }
}

class ThrowingTopicCleanup implements ProfileTopicCleanup {
  int calls = 0;

  @override
  Future<void> clearUniversityTopic() async {
    calls++;
    throw StateError('topic cleanup failed');
  }
}

void main() {
  testWidgets('Logout signs out and reaches /login even when topic cleanup throws',
      (tester) async {
    final auth = FakeAuthActions();
    final cleanup = ThrowingTopicCleanup();
    final router = GoRouter(
      initialLocation: '/profile',
      routes: [
        GoRoute(path: '/profile', builder: (_, __) => const ProfileScreen()),
        GoRoute(
          path: '/login',
          builder: (_, __) => const Scaffold(
            body: Center(child: Text('LOGIN PAGE')),
          ),
        ),
      ],
    );

    await tester.pumpWidget(ProviderScope(
      overrides: [
        authUidProvider.overrideWith((ref) => Stream.value('uid-1')),
        currentUserDocProvider.overrideWith((ref) => Stream.value(null)),
        selectedUniversityProvider.overrideWithValue(const AsyncValue.data(null)),
        profileAuthActionsProvider.overrideWithValue(auth),
        profileTopicCleanupProvider.overrideWithValue(cleanup),
      ],
      child: MaterialApp.router(routerConfig: router),
    ));
    await tester.pumpAndSettle();

    final logout = find.byKey(const Key('profile-logout'));
    await tester.scrollUntilVisible(
      logout,
      400,
      scrollable: find.byType(Scrollable).first,
    );
    expect(logout, findsOneWidget);
    await tester.tap(logout);
    await tester.pumpAndSettle();

    expect(auth.calls, 1);
    expect(cleanup.calls, 1);
    expect(find.text('LOGIN PAGE'), findsOneWidget);
  });
}
