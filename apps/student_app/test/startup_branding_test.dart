import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:uniqalbi_design_system/design_system.dart';

void main() {
  testWidgets('StartupGate paints a branded splash until Firebase is ready', (tester) async {
    final completer = Completer<void>();

    await tester.pumpWidget(MaterialApp(
      home: StartupGate<void>(
        initializer: () => completer.future,
        ready: (_) => const Text('READY'),
      ),
    ));

    expect(find.byType(UniQalbiLogo), findsOneWidget);
    expect(find.text('UniQalbi'), findsWidgets);
    expect(find.text('READY'), findsNothing);

    completer.complete();
    await tester.pumpAndSettle();
    expect(find.text('READY'), findsOneWidget);
    expect(find.byType(UniQalbiLogo), findsNothing);
  });

  testWidgets('StartupGate offers retry when initialization fails', (tester) async {
    var attempts = 0;
    await tester.pumpWidget(MaterialApp(
      home: StartupGate<void>(
        initializer: () async {
          attempts++;
          if (attempts == 1) throw StateError('offline');
        },
        ready: (_) => const Text('READY'),
      ),
    ));

    await tester.pumpAndSettle();
    expect(find.textContaining('offline'), findsOneWidget);
    expect(find.text('Retry'), findsOneWidget);

    await tester.tap(find.text('Retry'));
    await tester.pumpAndSettle();
    expect(attempts, 2);
    expect(find.text('READY'), findsOneWidget);
  });
}
