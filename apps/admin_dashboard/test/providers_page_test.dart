import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:uniqalbi_admin_dashboard/pages/providers_page.dart';
import 'package:uniqalbi_admin_dashboard/services/admin_api.dart';
import 'package:uniqalbi_api_client/api_client.dart';

class FakeAdminApi extends AdminApi {
  FakeAdminApi({this.createResponse}) : super(ApiClient(baseUrl: 'https://example.test', tokenProvider: () async => 'token'));

  final Map<String, dynamic>? createResponse;
  Map<String, dynamic>? lastCreatePayload;
  int createCalls = 0;

  @override
  Future<List<Map<String, dynamic>>> listProviders({String? universityId, String? status}) async => [];

  @override
  Future<Map<String, dynamic>> createProvider({
    required String email,
    required String displayName,
    required String universityId,
    required List<String> serviceCategoryKeys,
    required String temporaryPassword,
    String? phone,
  }) async {
    createCalls++;
    lastCreatePayload = {
      'email': email,
      'displayName': displayName,
      'universityId': universityId,
      'serviceCategoryKeys': serviceCategoryKeys,
      'temporaryPassword': temporaryPassword,
      'phone': phone,
    };
    return createResponse ?? {'uid': 'p1', 'status': 'pending', 'approved': false, 'temporaryPassword': temporaryPassword};
  }
}

Widget _harness(FakeAdminApi api) {
  return ProviderScope(
    overrides: [adminApiProvider.overrideWithValue(api)],
    child: const MaterialApp(
      home: Scaffold(
        body: ProvidersPage(
          testUniversities: [
            {'id': 'uni-a', 'name': 'Uni A'},
          ],
          testCategories: [
            {'id': 'food', 'name': 'Food'},
            {'id': 'health', 'name': 'Health'},
          ],
        ),
      ),
    ),
  );
}

Future<void> _openCreateDialog(WidgetTester tester, FakeAdminApi api) async {
  // The provider create dialog is dense; the default 800x600 test surface
  // overflows and hides the category chips.
  tester.view.physicalSize = const Size(1600, 1200);
  tester.view.devicePixelRatio = 1.0;
  await tester.pumpWidget(_harness(api));
  await tester.pumpAndSettle();
  await tester.tap(find.text('Create provider'));
  await tester.pumpAndSettle();
}

Future<void> _fillCreateForm(WidgetTester tester, {bool selectCategory = true}) async {
  await tester.enterText(find.widgetWithText(TextFormField, 'Email'), 'p@example.com');
  await tester.enterText(find.widgetWithText(TextFormField, 'Display name'), 'Provider One');
  await tester.enterText(find.widgetWithText(TextFormField, 'Temporary password'), 'TempPass123!');

  await tester.tap(find.descendant(of: find.byType(AlertDialog), matching: find.widgetWithText(DropdownButtonFormField<String>, 'University')));
  await tester.pumpAndSettle();
  await tester.tap(find.text('Uni A').last);
  await tester.pumpAndSettle();

  if (selectCategory) {
    final chip = find.widgetWithText(FilterChip, 'Food');
    await tester.ensureVisible(chip);
    await tester.tap(chip);
    await tester.pumpAndSettle();
  }
}

void main() {
  testWidgets('create provider validates empty category selection', (tester) async {
    final api = FakeAdminApi();
    await _openCreateDialog(tester, api);
    await _fillCreateForm(tester, selectCategory: false);

    await tester.tap(find.widgetWithText(FilledButton, 'Create'));
    await tester.pumpAndSettle();

    expect(find.text('Select at least one service category'), findsOneWidget);
    expect(api.createCalls, 0);
  });

  testWidgets('create provider shows success feedback and one-time password', (tester) async {
    final api = FakeAdminApi(createResponse: {
      'uid': 'p1',
      'status': 'pending',
      'approved': false,
      'temporaryPassword': 'TempPass123!',
    });
    await _openCreateDialog(tester, api);
    await _fillCreateForm(tester, selectCategory: true);

    await tester.tap(find.widgetWithText(FilledButton, 'Create'));
    await tester.pumpAndSettle();

    expect(api.createCalls, 1);
    expect(find.text('Provider created'), findsWidgets);
    expect(find.text('Copy this temporary password now. It will not be shown again.'), findsOneWidget);
    expect(find.text('TempPass123!'), findsOneWidget);

    await tester.tap(find.widgetWithText(FilledButton, 'Done'));
    await tester.pumpAndSettle();
  });

  testWidgets('create provider shows explicit error when password missing', (tester) async {
    final api = FakeAdminApi(createResponse: {
      'uid': 'p1',
      'status': 'pending',
      'approved': false,
    });
    await _openCreateDialog(tester, api);
    await _fillCreateForm(tester, selectCategory: true);

    await tester.tap(find.widgetWithText(FilledButton, 'Create'));
    await tester.pumpAndSettle();

    expect(api.createCalls, 1);
    expect(find.text('Provider created but no one-time password was returned. Reset the password to get a new one.'), findsOneWidget);
    expect(find.text('Copy this temporary password now. It will not be shown again.'), findsNothing);
  });
}
