// Widget tests for loading / empty / error states and responsive layout.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:uniqalbi_design_system/design_system.dart';

Widget _wrap(Widget child) => MaterialApp(home: Scaffold(body: child));

void _setView(WidgetTester tester, Size size) {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(() {
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
  });
}

void main() {
  testWidgets('EmptyState shows title, subtitle and icon', (tester) async {
    await tester.pumpWidget(_wrap(const EmptyState(
      title: 'Nothing here',
      subtitle: 'Try again later',
      icon: Icons.inbox_outlined,
    )));
    expect(find.text('Nothing here'), findsOneWidget);
    expect(find.text('Try again later'), findsOneWidget);
    expect(find.byIcon(Icons.inbox_outlined), findsOneWidget);
  });

  testWidgets('LoadingState renders a progress indicator', (tester) async {
    await tester.pumpWidget(_wrap(const LoadingState()));
    expect(find.byType(CircularProgressIndicator), findsWidgets);
  });

  testWidgets('ErrorState shows message and retry button', (tester) async {
    var tapped = false;
    await tester.pumpWidget(_wrap(ErrorState(
      message: 'Something broke',
      onRetry: () => tapped = true,
    )));
    expect(find.text('Something broke'), findsOneWidget);
    expect(find.text('Retry'), findsOneWidget);
    await tester.tap(find.text('Retry'));
    expect(tapped, isTrue);
  });

  testWidgets('AdaptiveScaffold uses a rail on wide screens', (tester) async {
    _setView(tester, const Size(1200, 900));
    await tester.pumpWidget(_wrap(AdaptiveScaffold(
      body: const Text('content'),
      currentIndex: 0,
      onNavTap: (_) {},
      navItems: const [
        GlassNavItem(Icons.home, 'Home'),
        GlassNavItem(Icons.person, 'Profile'),
      ],
    )));
    expect(find.byType(NavigationRail), findsOneWidget);
    expect(find.byType(BottomNavigationBar), findsNothing);
  });

  testWidgets('AdaptiveScaffold uses a bottom bar on narrow screens', (tester) async {
    _setView(tester, const Size(390, 844));
    await tester.pumpWidget(_wrap(AdaptiveScaffold(
      body: const Text('content'),
      currentIndex: 0,
      onNavTap: (_) {},
      navItems: const [
        GlassNavItem(Icons.home, 'Home'),
        GlassNavItem(Icons.person, 'Profile'),
      ],
    )));
    expect(find.byType(BottomNavigationBar), findsOneWidget);
    expect(find.byType(NavigationRail), findsNothing);
  });
}
