import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:uniqalbi_api_client/api_client.dart';
import 'package:uniqalbi_provider_dashboard/api/worker_api_client.dart';
import 'package:uniqalbi_provider_dashboard/domain/provider_policy.dart';
import 'package:uniqalbi_provider_dashboard/ui/provider_orders_tab.dart';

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

class FakeProviderOrdersApi extends WorkerApiClient {
  FakeProviderOrdersApi({this.orders = const <Map<String, dynamic>>[]})
      : super(
          api: ApiClient(baseUrl: 'https://example.test', tokenProvider: () async => 'token'),
        );

  final List<Map<String, dynamic>> orders;
  final List<String?> requestedServiceKeys = <String?>[];
  int archiveCalls = 0;
  int statusCalls = 0;
  String? lastCollection;
  String? lastOrderId;

  @override
  Future<List<Map<String, dynamic>>> getProviderOrders({
    String? serviceKey,
    String? status,
    int limit = 100,
  }) async {
    requestedServiceKeys.add(serviceKey);
    return orders
        .where((order) => serviceKey == null || '${order['serviceKey']}' == serviceKey)
        .where((order) => status == null || '${order['status']}' == status)
        .toList();
  }

  @override
  Future<Map<String, dynamic>> updateOrderStatus(
    String collection,
    String id,
    String status,
  ) async {
    statusCalls++;
    lastCollection = collection;
    lastOrderId = id;
    return <String, dynamic>{'id': id, 'status': status};
  }

  @override
  Future<void> archiveOrder(String collection, String id) async {
    archiveCalls++;
    lastCollection = collection;
    lastOrderId = id;
  }
}

void main() {
  group('WorkerApiClient provider orders', () {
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

    test('getProviderOrders sends service/status/limit filters', () async {
      adapter.enqueueJson(<String, dynamic>{
        'data': <dynamic>[
          <String, dynamic>{
            'id': 'o1',
            'collection': 'food_orders',
            'serviceKey': 'food',
            'status': 'completed',
          },
        ],
      });

      final orders = await api.getProviderOrders(serviceKey: 'food', status: 'completed', limit: 25);

      expect(orders.single['id'], 'o1');
      final request = adapter.requests.single;
      expect(request.method, 'GET');
      expect(request.path, '/api/provider/orders');
      expect(
        request.queryParameters,
        equals(<String, dynamic>{'serviceKey': 'food', 'status': 'completed', 'limit': 25}),
      );
    });

    test('status and archive use the provider Worker endpoints', () async {
      adapter.enqueueJson(<String, dynamic>{'data': <String, dynamic>{'id': 'o1'}});
      await api.updateOrderStatus('food_orders', 'o 1', 'completed');
      var request = adapter.requests.single;
      expect(request.method, 'PATCH');
      expect(request.path, '/api/provider/orders/food_orders/o%201/status');
      expect(request.data, equals(<String, dynamic>{'status': 'completed'}));

      adapter.enqueueJson(<String, dynamic>{});
      await api.archiveOrder('food_orders', 'o1');
      request = adapter.requests.last;
      expect(request.method, 'POST');
      expect(request.path, '/api/provider/orders/food_orders/o1/archive');
    });
  });

  group('ProviderOrdersTab', () {
    final categories = <ProviderCategory>[
      const ProviderCategory(key: 'food', name: 'Food', icon: Icons.restaurant_menu),
    ];

    Future<void> pumpTab(WidgetTester tester, FakeProviderOrdersApi api) async {
      tester.view.physicalSize = const Size(1400, 1000);
      tester.view.devicePixelRatio = 1.0;
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: ProviderOrdersTab(api: api, categories: categories),
        ),
      ));
      await tester.pumpAndSettle();
    }

    testWidgets('groups orders by service and shows order details', (tester) async {
      final api = FakeProviderOrdersApi(orders: <Map<String, dynamic>>[
        <String, dynamic>{
          'id': 'order-12345',
          'collection': 'food_orders',
          'serviceKey': 'food',
          'universityId': 'uni-a',
          'providerId': 'provider-a',
          'status': 'completed',
          'totalMinor': 1250,
          'currency': 'LKR',
          'itemCount': 2,
        },
      ]);
      await pumpTab(tester, api);

      expect(find.text('Food'), findsWidgets);
      expect(find.text('Order #order-12…'), findsOneWidget);
      expect(
        find.textContaining('uni-a • provider-a • 2 item(s) • LKR 12.50'),
        findsOneWidget,
      );
    });

    testWidgets('archives a completed order', (tester) async {
      final api = FakeProviderOrdersApi(orders: <Map<String, dynamic>>[
        <String, dynamic>{
          'id': 'o1',
          'collection': 'food_orders',
          'serviceKey': 'food',
          'status': 'completed',
        },
      ]);
      await pumpTab(tester, api);

      await tester.tap(find.byTooltip('Archive completed order'));
      await tester.pumpAndSettle();

      expect(api.archiveCalls, 1);
      expect(api.lastCollection, 'food_orders');
      expect(api.lastOrderId, 'o1');
    });

    testWidgets('shows only assigned services and hides foreign-category orders', (tester) async {
      final api = FakeProviderOrdersApi(orders: <Map<String, dynamic>>[
        <String, dynamic>{
          'id': 'food-1',
          'collection': 'food_orders',
          'serviceKey': 'food',
          'status': 'pending',
        },
        <String, dynamic>{
          'id': 'transport-1',
          'collection': 'transport_bookings',
          'serviceKey': 'transport',
          'status': 'pending',
        },
        <String, dynamic>{
          'id': 'jobs-1',
          'collection': 'job_applications',
          'serviceKey': 'jobs',
          'status': 'applied',
        },
      ]);
      await pumpTab(tester, api);

      expect(find.text('Order #food-1'), findsOneWidget);
      expect(find.text('Order #transpor…'), findsNothing);
      expect(find.text('Order #jobs-1'), findsNothing);
      expect(find.text('Transport'), findsNothing);
      expect(find.text('Jobs'), findsNothing);
      expect(find.text('Food'), findsWidgets);
      expect(api.requestedServiceKeys.every((key) => key == null || key == 'food'), isTrue);
    });

    testWidgets('shows a single empty state when no services are assigned', (tester) async {
      tester.view.physicalSize = const Size(1400, 1000);
      tester.view.devicePixelRatio = 1.0;
      final api = FakeProviderOrdersApi();
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: ProviderOrdersTab(api: api, categories: const <ProviderCategory>[]),
        ),
      ));
      await tester.pumpAndSettle();

      expect(find.text('No assigned services'), findsOneWidget);
      expect(find.text('All'), findsNothing);
      expect(find.text('Food'), findsNothing);
      expect(find.text('Transport'), findsNothing);
      expect(find.text('Accommodation'), findsNothing);
      expect(find.text('Healthcare'), findsNothing);
      expect(find.text('Jobs'), findsNothing);
    });
  });
}
