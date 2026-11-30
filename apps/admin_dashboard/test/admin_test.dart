import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:uniqalbi_admin_dashboard/pages/login_page.dart';
import 'package:uniqalbi_admin_dashboard/services/admin_auth.dart';
import 'package:uniqalbi_admin_dashboard/utils/admin_exporter.dart';
import 'package:uniqalbi_admin_dashboard/widgets/charts.dart';

void main() {
  testWidgets('AdminLoginPage renders credentials form', (tester) async {
    await tester.pumpWidget(const ProviderScope(child: MaterialApp(home: AdminLoginPage())));
    expect(find.text('UniQalbi Admin'), findsOneWidget);
    expect(find.byType(TextField), findsNWidgets(2));
    expect(find.text('Sign In'), findsOneWidget);
  });

  test('CSV export escapes quotes and commas', () {
    final csv = adminExporter.buildCsv(
      ['name', 'note'],
      [
        ['Rice, large', 'He said "hello"'],
      ],
    );
    expect(csv, contains('"Rice, large"'));
    expect(csv, contains('"He said ""hello"""'));
  });

  test('CSV export neutralizes spreadsheet formula injection', () {
    final csv = adminExporter.buildCsv(
      ['value'],
      [
        ['=HYPERLINK("http://evil")'],
        ['+1+1'],
        ['@SUM(A1)'],
        ['-1+1'],
      ],
    );
    expect(csv, contains('"\'=HYPERLINK(""http://evil"")"'));
    expect(csv, contains("\"'+1+1\""));
    expect(csv, contains('"\'@SUM(A1)"'));
    expect(csv, contains('"\'-1+1"'));
  });

  test('admin route access is role-aware', () {
    expect(canAccessRoute('super_admin', '/universities'), isTrue);
    expect(canAccessRoute('platform_admin', '/universities'), isTrue);
    expect(canAccessRoute('student', '/overview'), isFalse);
    expect(canAccessRoute('content_moderator', '/audit'), isFalse);
    expect(navigationFor('content_moderator').map((n) => n.path), contains('/moderation'));
  });

  test('orders admins can only reach the unified orders screen', () {
    final nav = navigationFor(roleOrdersAdmin).map((item) => item.path).toList();
    expect(nav, equals(<String>['/food/orders']));
    expect(canAccessRoute(roleOrdersAdmin, '/food/orders'), isTrue);
    expect(canAccessRoute(roleOrdersAdmin, '/overview'), isFalse);
    expect(canAccessRoute(roleOrdersAdmin, '/orders-admins'), isFalse);
    expect(canAccessRoute(roleOrdersAdmin, '/listings'), isFalse);
    expect(landingFor(roleOrdersAdmin), '/food/orders');
    expect(landingFor(roleSuperAdmin), '/overview');
    expect(isPrivilegedRole(roleOrdersAdmin), isFalse);
  });

  test('only super admins manage orders admins', () {
    expect(canAssignRole(roleSuperAdmin, roleOrdersAdmin), isTrue);
    expect(canAssignRole(rolePlatformAdmin, roleOrdersAdmin), isFalse);
    expect(canAssignRole(roleUniversityAdmin, roleOrdersAdmin), isFalse);
    expect(canAssignRole(roleOrdersAdmin, roleSuperAdmin), isFalse);
    expect(canAccessRoute(roleSuperAdmin, '/orders-admins'), isTrue);
    expect(canAccessRoute(rolePlatformAdmin, '/orders-admins'), isFalse);
  });

  test('admin session carries an assigned university', () {
    const session = AdminSession(
      role: roleOrdersAdmin,
      universityId: 'uni-a',
      status: 'active',
    );
    expect(adminRoles.contains(session.role), isTrue);
    expect(session.status, 'active');
    expect(session.universityId, 'uni-a');
  });

  test('providers nav matches backend admin roles', () {
    final providerNav =
        adminNavigation.firstWhere((item) => item.path == '/providers');
    expect(
      providerNav.roles,
      equals(<String>{
        roleSuperAdmin,
        rolePlatformAdmin,
        roleUniversityAdmin,
      }),
    );
    expect(canAccessRoute(roleOperationsManager, '/providers'), isFalse);
    expect(
      navigationFor(roleOperationsManager).map((n) => n.path),
      isNot(contains('/providers')),
    );
    expect(canAccessRoute(roleUniversityAdmin, '/providers'), isTrue);
  });

  testWidgets('AdminCharts renders bars for supplied data', (tester) async {
    await tester.pumpWidget(const MaterialApp(
      home: Scaffold(body: AdminCharts(data: {'users': 3, 'orders': 7})),
    ));
    expect(find.byType(BarChart), findsOneWidget);
  });
}
