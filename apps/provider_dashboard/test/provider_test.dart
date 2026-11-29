import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:uniqalbi_provider_dashboard/ui/auth_screens.dart';

void main() {
  testWidgets('ProviderLoginScreen renders credentials form', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: ProviderLoginScreen()));
    expect(find.text('Provider Login'), findsOneWidget);
    expect(find.byType(TextFormField), findsNWidgets(2));
    expect(find.text('Sign In'), findsOneWidget);
  });

  testWidgets('login form validates inputs before calling sign-in', (tester) async {
    var calls = 0;
    await tester.pumpWidget(MaterialApp(
      home: ProviderLoginScreen(signIn: (email, password) async {
        calls++;
      }),
    ));
    await tester.tap(find.text('Sign In'));
    await tester.pumpAndSettle();
    expect(calls, 0);
    expect(find.text('Enter your email'), findsOneWidget);

    await tester.enterText(find.byType(TextFormField).at(0), 'not-an-email');
    await tester.enterText(find.byType(TextFormField).at(1), '123');
    await tester.tap(find.text('Sign In'));
    await tester.pumpAndSettle();
    expect(calls, 0);
    expect(find.text('Enter a valid email'), findsOneWidget);
    expect(find.text('Password must be at least 6 characters'), findsOneWidget);
  });

  testWidgets('valid credentials invoke injected sign-in and callback', (tester) async {
    var calls = 0;
    var signedIn = false;
    await tester.pumpWidget(MaterialApp(
      home: ProviderLoginScreen(
        signIn: (email, password) async {
          calls++;
          expect(email, 'provider@example.com');
          expect(password, 'password123');
        },
        onSignedIn: () {
          signedIn = true;
        },
      ),
    ));
    await tester.enterText(find.byType(TextFormField).at(0), 'provider@example.com');
    await tester.enterText(find.byType(TextFormField).at(1), 'password123');
    await tester.tap(find.text('Sign In'));
    await tester.pumpAndSettle();
    expect(calls, 1);
    expect(signedIn, isTrue);
  });
}
