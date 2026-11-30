import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:uniqalbi_design_system/design_system.dart';

void main() {
  // These tests intentionally pump the same widget tree main() uses: there is
  // no MaterialApp above StartupGate. A regression here previously caused a
  // first-frame Directionality null check on web and Android.
  testWidgets('StartupGate paints a branded splash until Firebase is ready',
      (tester) async {
    final completer = Completer<void>();

    await tester.pumpWidget(
      StartupGate<void>(
        initializer: () => completer.future,
        ready: (_) => const Directionality(
          textDirection: TextDirection.ltr,
          child: Text('READY'),
        ),
      ),
    );

    expect(find.byType(UniQalbiLogo), findsOneWidget);
    expect(find.text('UniQalbi'), findsWidgets);
    expect(find.text('READY'), findsNothing);

    completer.complete();
    await tester.pumpAndSettle();
    expect(find.text('READY'), findsOneWidget);
    expect(find.byType(UniQalbiLogo), findsNothing);
  });

  testWidgets('StartupGate offers retry when initialization fails',
      (tester) async {
    var attempts = 0;
    await tester.pumpWidget(
      StartupGate<void>(
        initializer: () async {
          attempts++;
          if (attempts == 1) throw StateError('offline');
        },
        ready: (_) => const Directionality(
          textDirection: TextDirection.ltr,
          child: Text('READY'),
        ),
      ),
    );

    await tester.pumpAndSettle();
    expect(
        find.textContaining('Check your internet connection'), findsOneWidget);
    expect(find.text('Retry'), findsOneWidget);

    await tester.tap(find.text('Retry'));
    await tester.pumpAndSettle();
    expect(attempts, 2);
    expect(find.text('READY'), findsOneWidget);
  });

  testWidgets(
      'StartupGate paints ready when a nullable result completes with null',
      (tester) async {
    final completer = Completer<Object?>();
    await tester.pumpWidget(
      StartupGate<Object?>(
        initializer: () => completer.future,
        ready: (value) => Directionality(
          textDirection: TextDirection.ltr,
          child: Text('VALUE $value'),
        ),
      ),
    );

    completer.complete(null);
    await tester.pumpAndSettle();
    expect(find.text('VALUE null'), findsOneWidget);
    expect(find.byType(UniQalbiLogo), findsNothing);
    expect(find.text('Retry'), findsNothing);
  });

  testWidgets('Global error screen is branded and hides raw null errors',
      (tester) async {
    await tester
        .pumpWidget(BrandedErrorScreen(error: StateError('Null value')));

    expect(find.byType(UniQalbiLogo), findsOneWidget);
    expect(
        find.textContaining('A required value was not ready'), findsOneWidget);
    expect(find.textContaining('Null value'), findsNothing);
  });

  test('friendlyStartupError rewrites raw cast/null errors', () {
    expect(
      friendlyStartupError(StateError(
          'type \'Null\' is not a subtype of type \'User\' in type cast')),
      contains('A required value was not ready'),
    );
  });
}
