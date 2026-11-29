import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:uniqalbi_provider_dashboard/ui/auth_screens.dart';

void main() {
  testWidgets('gate states show clear messages and sign out', (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: ProviderMessageScreen(
        icon: Icons.hourglass_top,
        title: 'Approval pending',
        message: 'Your provider account is pending approval.',
        onSignOut: () {},
      ),
    ));
    expect(find.text('Approval pending'), findsOneWidget);
    expect(find.text('Your provider account is pending approval.'), findsOneWidget);
    expect(find.text('Sign out'), findsWidgets);
  });
}
