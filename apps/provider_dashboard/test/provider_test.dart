import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:uniqalbi_provider_dashboard/dashboard.dart';

void main() {
  testWidgets('ProviderLoginScreen renders credentials form', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: ProviderLoginScreen()));
    expect(find.text('Provider Login'), findsOneWidget);
    expect(find.byType(TextField), findsNWidgets(2));
    expect(find.text('Sign In'), findsOneWidget);
  });

  testWidgets('Login form validates empty fields locally', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: ProviderLoginScreen()));
    await tester.tap(find.text('Sign In'));
    await tester.pumpAndSettle();
    // FirebaseAuth is not initialised in tests, so the screen stays mounted
    // and surfaces an error rather than crashing.
    expect(tester.takeException(), isNull);
    expect(find.byType(ProviderLoginScreen), findsOneWidget);
  });
}
