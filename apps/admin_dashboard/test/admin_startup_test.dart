import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:uniqalbi_admin_dashboard/app.dart';
import 'package:uniqalbi_admin_dashboard/pages/checking_page.dart';
import 'package:uniqalbi_admin_dashboard/services/admin_auth.dart';
import 'package:uniqalbi_design_system/design_system.dart';

void main() {
  testWidgets('AdminApp paints branded login with a fake auth session', (tester) async {
    final gate = AdminAuthGate.withSession(const AdminSession());

    await tester.pumpWidget(ProviderScope(
      overrides: [adminAuthGateProvider.overrideWith((ref) => gate)],
      child: const AdminApp(),
    ));
    await tester.pumpAndSettle();

    expect(find.text('UniQalbi Admin'), findsWidgets);
    expect(find.text('Sign In'), findsOneWidget);
    expect(find.byType(Scaffold), findsWidgets);
  });

  testWidgets('Admin checking page always paints a branded frame', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: AdminCheckingPage()));

    expect(find.byType(UniQalbiLogo), findsOneWidget);
    expect(find.text('UniQalbi'), findsOneWidget);
    expect(find.textContaining('Verifying administrator access'), findsOneWidget);
  });
}
