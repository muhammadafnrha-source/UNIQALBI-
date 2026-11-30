import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:uniqalbi_api_client/api_client.dart';
import 'package:uniqalbi_provider_dashboard/api/worker_api_client.dart';
import 'package:uniqalbi_provider_dashboard/domain/provider_policy.dart';
import 'package:uniqalbi_provider_dashboard/ui/listings_tab.dart';
import 'package:uniqalbi_shared_models/shared_models.dart';

class RecordingAdapter implements HttpClientAdapter {
  static const Map<String, List<String>> _jsonHeaders = <String, List<String>>{
    'content-type': <String>['application/json'],
  };

  final List<RequestOptions> requests = <RequestOptions>[];
  final List<ResponseBody> _responses = <ResponseBody>[];

  void enqueueJson(Object body, {int statusCode = 200}) {
    _responses.add(
      ResponseBody.fromString(jsonEncode(body), statusCode, headers: _jsonHeaders),
    );
  }

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options);
    if (_responses.isEmpty) {
      return ResponseBody.fromString('{}', 200, headers: _jsonHeaders);
    }
    return _responses.removeAt(0);
  }

  @override
  void close({bool force = false}) {}
}

class FakeCreateApi extends WorkerApiClient {
  FakeCreateApi({this.error, this.created});

  final Object? error;
  final ServiceListing? created;
  ListingDraft? savedDraft;
  int updateCalls = 0;

  @override
  Future<ServiceListing> createListing(ListingDraft draft) async {
    savedDraft = draft;
    if (error != null) throw error!;
    return created ??
        ServiceListing(
          id: 'new-listing',
          serviceKey: draft.serviceKey,
          providerId: 'p1',
          universityId: 'uni-a',
          categoryId: draft.categoryId,
          title: draft.title,
          priceMinor: draft.offerPriceMinor ?? draft.originalPriceMinor,
          originalPriceMinor: draft.originalPriceMinor,
          offerPriceMinor: draft.offerPriceMinor,
          currency: draft.currency,
          available: draft.available,
        );
  }

  @override
  Future<ServiceListing> updateListing(ListingDraft draft) async {
    updateCalls++;
    return createListing(draft);
  }
}

void main() {
  group('create listing payload and response', () {
    late RecordingAdapter adapter;
    late WorkerApiClient api;

    setUp(() {
      adapter = RecordingAdapter();
      final client = ApiClient(
        baseUrl: 'https://api.example.test',
        tokenProvider: () async => 'token',
      );
      client.dio.httpClientAdapter = adapter;
      api = WorkerApiClient.withApi(client);
    });

    test('POSTs every required field without universityId and parses the flat response', () async {
      adapter.enqueueJson(<String, dynamic>{
        'data': <String, dynamic>{
          'id': 'new-listing',
          'serviceKey': 'jobs',
          'providerId': 'p1',
          'universityId': 'uni-a',
          'categoryId': 'cat-jobs',
          'title': 'Campus tutor',
          'originalPriceMinor': 850,
          'offerPriceMinor': 700,
          'priceMinor': 700,
          'currency': 'LKR',
          'available': true,
          'approvalStatus': 'pending',
          'status': 'pending',
        },
      });
      final listing = await api.createListing(ListingDraft(
        serviceKey: 'jobs',
        title: 'Campus tutor',
        description: 'Help with exams',
        priceMinor: 700,
        originalPriceMinor: 850,
        offerPriceMinor: 700,
        currency: 'LKR',
        categoryId: 'cat-jobs',
        imageUrl: '',
        available: true,
      ));

      final request = adapter.requests.single;
      expect(request.method, 'POST');
      expect(request.path, '/api/provider/listings');
      final payload = request.data as Map<String, dynamic>;
      expect(payload, containsPair('serviceKey', 'jobs'));
      expect(payload, containsPair('title', 'Campus tutor'));
      expect(payload, containsPair('currency', 'LKR'));
      expect(payload, containsPair('originalPriceMinor', 850));
      expect(payload, containsPair('offerPriceMinor', 700));
      expect(payload, containsPair('categoryId', 'cat-jobs'));
      expect(payload, containsPair('available', true));
      for (final forbidden in <String>[
        'universityId', 'providerId', 'vendorId', 'approvalStatus', 'status', 'role', 'approved',
      ]) {
        expect(payload.containsKey(forbidden), isFalse, reason: '$forbidden must be Worker-owned');
      }
      expect(listing.id, 'new-listing');
      expect(listing.originalPriceMinor, 850);
      expect(listing.offerPriceMinor, 700);
      expect(listing.effectivePriceMinor, 700);
      expect(listing.categoryId, 'cat-jobs');
    });

    test('food details and a real meal category id are sent', () async {
      adapter.enqueueJson(<String, dynamic>{
        'data': <String, dynamic>{
          'id': 'meal-1-listing',
          'serviceKey': 'food',
          'categoryId': 'meal-1',
          'title': 'Rice and curry',
          'originalPriceMinor': 500,
          'priceMinor': 500,
          'currency': 'LKR',
          'available': true,
        },
      });
      await api.createListing(ListingDraft(
        serviceKey: 'food',
        title: 'Rice and curry',
        description: '',
        priceMinor: 500,
        currency: 'LKR',
        categoryId: 'meal-1',
        imageUrl: '',
        available: true,
        ingredients: const <String>['rice', 'lentils'],
        allergens: const <String>['peanuts'],
        variations: const <Map<String, dynamic>>[
          <String, dynamic>{'name': 'Large', 'priceMinor': 600},
        ],
        addons: const <Map<String, dynamic>>[],
        stock: 12,
        prepTimeMinutes: 15,
        mealSchedule: const <String>['lunch'],
      ));

      final payload = adapter.requests.single.data as Map<String, dynamic>;
      expect(payload['categoryId'], 'meal-1');
      expect(payload['ingredients'], <String>['rice', 'lentils']);
      expect(payload['allergens'], <String>['peanuts']);
      expect(payload['variations'], <dynamic>[
        <String, dynamic>{'name': 'Large', 'priceMinor': 600},
      ]);
      expect(payload['stock'], 12);
      expect(payload['prepTimeMinutes'], 15);
      expect(payload['mealSchedule'], <String>['lunch']);
      expect(payload.containsKey('universityId'), isFalse);
    });

    test('403 and 500 Worker errors are surfaced verbatim', () async {
      adapter.enqueueJson(<String, dynamic>{
        'error': <String, dynamic>{
          'code': 'FORBIDDEN',
          'message': 'Provider is not assigned to food',
        },
      }, statusCode: 403);
      await expectLater(
        api.createListing(ListingDraft(
          serviceKey: 'food',
          title: 'Meal',
          description: '',
          priceMinor: 500,
          currency: 'LKR',
          categoryId: 'breakfast',
          imageUrl: '',
          available: true,
        )),
        throwsA(isA<WorkerApiException>()
            .having((e) => e.statusCode, 'statusCode', 403)
            .having((e) => e.message, 'message', 'Provider is not assigned to food')),
      );

      adapter.enqueueJson(<String, dynamic>{}, statusCode: 500);
      await expectLater(
        api.createListing(ListingDraft(
          serviceKey: 'jobs',
          title: 'Tutor',
          description: '',
          priceMinor: 500,
          currency: 'LKR',
          categoryId: 'cat-jobs',
          imageUrl: '',
          available: true,
        )),
        throwsA(isA<WorkerApiException>().having(
          (e) => e.message,
          'message',
          contains('server could not complete'),
        )),
      );
    });
  });

  group('listing editor dialog', () {
    const categories = <ProviderCategory>[
      ProviderCategory(key: 'jobs', name: 'Jobs', icon: Icons.work, id: 'cat-jobs'),
    ];

    Future<void> pumpEditor(WidgetTester tester, FakeCreateApi api, VoidCallback onChanged) async {
      tester.view.physicalSize = const Size(1400, 1000);
      tester.view.devicePixelRatio = 1.0;
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: ProviderListingsTab(
            api: api,
            uid: 'p1',
            categories: categories,
            listings: const <ServiceListing>[],
            onChanged: onChanged,
          ),
        ),
      ));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Add jobs listing'));
      await tester.pumpAndSettle();
      // Set editing values directly: showing the test keyboard resizes the
      // dialog's MediaQuery and makes its scroll view untestable.
      Future<void> fill(int index, String text) async {
        final editable = tester.widget<EditableText>(
          find.descendant(
            of: find.byType(TextFormField).at(index),
            matching: find.byType(EditableText),
          ),
        );
        editable.controller.value = TextEditingValue(text: text);
        await tester.pump();
      }

      await fill(0, 'Campus tutor');
      await fill(2, '8.50');
      await fill(3, '7.00');
    }

    testWidgets('closes and refreshes only after a confirmed create', (tester) async {
      final api = FakeCreateApi();
      var refreshes = 0;
      await pumpEditor(tester, api, () => refreshes++);
      await tester.tap(find.widgetWithText(ElevatedButton, 'Save'));
      await tester.pumpAndSettle();

      expect(api.savedDraft, isNotNull);
      expect(api.savedDraft!.serviceKey, 'jobs');
      expect(api.savedDraft!.categoryId, 'cat-jobs');
      expect(api.savedDraft!.originalPriceMinor, 850);
      expect(api.savedDraft!.offerPriceMinor, 700);
      expect(refreshes, 1);
      expect(find.text('New jobs listing'), findsNothing);
    });

    testWidgets('keeps the dialog open and shows a clear error on 403', (tester) async {
      final api = FakeCreateApi(
        error: const WorkerApiException(403, 'FORBIDDEN', 'Provider is not assigned to jobs'),
      );
      var refreshes = 0;
      await pumpEditor(tester, api, () => refreshes++);
      await tester.tap(find.widgetWithText(ElevatedButton, 'Save'));
      await tester.pumpAndSettle();

      expect(find.textContaining('Save failed: Provider is not assigned to jobs'), findsOneWidget);
      expect(find.text('New jobs listing'), findsOneWidget);
      expect(refreshes, 0);
    });
  });
}
