import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:uniqalbi_design_system/design_system.dart';

void main() {
  testWidgets(
      'BrandedStartupScreen paints standalone without a MaterialApp ancestor',
      (tester) async {
    await tester.pumpWidget(const BrandedStartupScreen(message: 'Starting…'));

    expect(find.byType(UniQalbiLogo), findsOneWidget);
    expect(find.text('UniQalbi'), findsOneWidget);
    expect(find.text('Starting…'), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
  });

  testWidgets('BrandedStartupScreen paints a safe error standalone',
      (tester) async {
    await tester.pumpWidget(
      BrandedStartupScreen(
          error: StateError('Null check operator used on a null value')),
    );

    expect(find.byType(UniQalbiLogo), findsOneWidget);
    expect(
        find.textContaining('A required value was not ready'), findsOneWidget);
    expect(find.textContaining('Null check operator'), findsNothing);
  });

  testWidgets(
      'StartupGate paints its first frame without a MaterialApp ancestor',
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
    expect(find.text('READY'), findsNothing);

    completer.complete();
    await tester.pumpAndSettle();
    expect(find.text('READY'), findsOneWidget);
  });

  testWidgets('BrandedErrorScreen paints without a MaterialApp ancestor',
      (tester) async {
    await tester
        .pumpWidget(BrandedErrorScreen(error: StateError('Null value')));

    expect(find.byType(UniQalbiLogo), findsOneWidget);
    expect(
        find.textContaining('A required value was not ready'), findsOneWidget);
  });
}
