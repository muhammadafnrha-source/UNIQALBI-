import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:uniqalbi_admin_dashboard/pages/orders_admins_page.dart';
import 'package:uniqalbi_admin_dashboard/services/admin_api.dart';
import 'package:uniqalbi_api_client/api_client.dart';

class FakeOrdersAdminApi extends AdminApi {
  FakeOrdersAdminApi({this.createResponse})
      : super(ApiClient(baseUrl: 'https://example.test', tokenProvider: () async => 'token'));

  final Map<String, dynamic>? createResponse;
  Map<String, dynamic>? lastCreatePayload;
  int createCalls = 0;

  @override
  Future<List<Map<String, dynamic>>> listOrdersAdmins({
    String? universityId,
    String? status,
  }) async =>
      const <Map<String, dynamic>>[];

  @override
  Future<Map<String, dynamic>> createOrdersAdmin({
    required String email,
    required String displayName,
    required String universityId,
    String? phone,
    String? temporaryPassword,
  }) async {
    createCalls++;
    lastCreatePayload = <String, dynamic>{
      'email': email,
      'displayName': displayName,
      'universityId': universityId,
      'phone': phone,
      'temporaryPassword': temporaryPassword,
    };
    return createResponse ?? const <String, dynamic>{
      'uid': 'oa-1',
      'role': 'orders_admin',
      'status': 'active',
      'temporaryPassword': 'Minted123!',
    };
  }
}

Widget _harness(FakeOrdersAdminApi api) {
  return ProviderScope(
    overrides: [adminApiProvider.overrideWithValue(api)],
    child: MaterialApp(
      home: Scaffold(
        body: OrdersAdminsPage(
          testUniversities: const <Map<String, dynamic>>[
            <String, dynamic>{'id': 'uni-a', 'name': 'Uni A'},
          ],
        ),
      ),
    ),
  );
}

Future<void> _openCreateDialog(WidgetTester tester, FakeOrdersAdminApi api) async {
  tester.view.physicalSize = const Size(1600, 1200);
  tester.view.devicePixelRatio = 1.0;
  await tester.pumpWidget(_harness(api));
  await tester.pumpAndSettle();
  await tester.tap(find.text('Create Orders Admin'));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('create orders admin requires a university', (tester) async {
    final api = FakeOrdersAdminApi();
    await _openCreateDialog(tester, api);
    await tester.enterText(find.widgetWithText(TextFormField, 'Email'), 'oa@example.com');
    await tester.enterText(find.widgetWithText(TextFormField, 'Display name'), 'Orders One');

    await tester.tap(find.widgetWithText(FilledButton, 'Create'));
    await tester.pumpAndSettle();

    expect(find.text('Select a university'), findsOneWidget);
    expect(api.createCalls, 0);
  });

  testWidgets('create orders admin shows worker-minted one-time password', (tester) async {
    final api = FakeOrdersAdminApi(createResponse: const <String, dynamic>{
      'uid': 'oa-1',
      'role': 'orders_admin',
      'temporaryPassword': 'Minted123!',
    });
    await _openCreateDialog(tester, api);
    await tester.enterText(find.widgetWithText(TextFormField, 'Email'), 'oa@example.com');
    await tester.enterText(find.widgetWithText(TextFormField, 'Display name'), 'Orders One');

    final dropdown = find.descendant(
      of: find.byType(AlertDialog),
      matching: find.widgetWithText(DropdownButtonFormField<String>, 'University'),
    );
    await tester.tap(dropdown);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Uni A').last);
    await tester.pumpAndSettle();

    await tester.tap(find.widgetWithText(FilledButton, 'Create'));
    await tester.pumpAndSettle();

    expect(api.createCalls, 1);
    expect(api.lastCreatePayload?['universityId'], 'uni-a');
    expect(api.lastCreatePayload?['temporaryPassword'], isNull);
    expect(find.text('Orders Admin created'), findsWidgets);
    expect(find.text('Copy this temporary password now. It will not be shown again.'), findsOneWidget);
    expect(find.text('Minted123!'), findsOneWidget);

    await tester.tap(find.widgetWithText(FilledButton, 'Done'));
    await tester.pumpAndSettle();
  });

  testWidgets('explicit password is sent once and shown in the dialog', (tester) async {
    final api = FakeOrdersAdminApi();
    await _openCreateDialog(tester, api);
    await tester.enterText(find.widgetWithText(TextFormField, 'Email'), 'oa@example.com');
    await tester.enterText(find.widgetWithText(TextFormField, 'Display name'), 'Orders One');
    await tester.enterText(find.widgetWithText(TextFormField, 'Password (optional)'), 'Chosen123!');

    final dropdown = find.descendant(
      of: find.byType(AlertDialog),
      matching: find.widgetWithText(DropdownButtonFormField<String>, 'University'),
    );
    await tester.tap(dropdown);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Uni A').last);
    await tester.pumpAndSettle();

    await tester.tap(find.widgetWithText(FilledButton, 'Create'));
    await tester.pumpAndSettle();

    expect(api.lastCreatePayload?['temporaryPassword'], 'Chosen123!');
    expect(find.text('Minted123!'), findsOneWidget);
  });
}
