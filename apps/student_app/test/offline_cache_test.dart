// Unit tests for the cache-aside repository and offline write queue.
import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:uniqalbi_api_client/api_client.dart';
import 'package:uniqalbi_student_app/data/local/memory_offline_store.dart';
import 'package:uniqalbi_student_app/data/local/offline_cache.dart';

class _FakeAdapter implements HttpClientAdapter {
  bool offline = false;
  final Map<String, dynamic> payloads = {};

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    if (offline) {
      throw DioException.connectionError(requestOptions: options, reason: 'no network');
    }
    final body = jsonEncode({
      'data': payloads[options.path] ?? const [],
    });
    return ResponseBody.fromString(
      body,
      200,
      headers: {Headers.contentTypeHeader: [Headers.jsonContentType]},
    );
  }

  @override
  void close({bool force = false}) {}
}

void main() {
  late _FakeAdapter adapter;
  late OfflineCache cache;

  setUp(() {
    adapter = _FakeAdapter();
    final api = ApiClient(baseUrl: 'http://test', tokenProvider: () async => null);
    api.dio.httpClientAdapter = adapter;
    cache = OfflineCache(store: MemoryOfflineStore(), api: api);
  });

  test('fetches from network and caches the result', () async {
    adapter.payloads['/api/food/items'] = [
      {'id': '1', 'name': 'Rice'},
    ];
    final first = await cache.readList('/api/food/items');
    expect(first.single['name'], 'Rice');

    adapter.offline = true;
    final second = await cache.readList('/api/food/items');
    expect(second.single['name'], 'Rice');
  });

  test('uses a query-normalised cache key', () async {
    adapter.payloads['/api/jobs'] = [
      {'id': '1'},
    ];
    await cache.readList('/api/jobs', query: {'b': '2', 'a': '1'});
    adapter.offline = true;
    final rows = await cache.readList('/api/jobs', query: {'a': '1', 'b': '2'});
    expect(rows, hasLength(1));
  });

  test('serves stale cache when the network is unavailable', () async {
    adapter.payloads['/api/transport/routes'] = [
      {'id': 'r1'},
    ];
    await cache.readList('/api/transport/routes');
    adapter.offline = true;
    final rows = await cache.readList('/api/transport/routes');
    expect(rows.single['id'], 'r1');
  });

  test('throws when offline with no cache', () async {
    adapter.offline = true;
    await expectLater(
      cache.readList('/api/healthcare/providers'),
      throwsA(isA<DioException>()),
    );
  });

  test('queues a write when offline and replays it later', () async {
    adapter.offline = true;
    await expectLater(
      cache.write('POST', '/api/food/orders', body: {'total': 100}),
      throwsA(isA<WriteQueuedException>()),
    );
    expect((await cache.store.pendingWrites()), hasLength(1));

    adapter.offline = false;
    final synced = await cache.syncPendingWrites();
    expect(synced, 1);
    expect(await cache.store.pendingWrites(), isEmpty);
  });

  test('failed replay keeps the write queued with an attempt count', () async {
    adapter.offline = true;
    try {
      await cache.write('POST', '/api/community/posts', body: {'text': 'hi'});
    } on WriteQueuedException {
      // expected
    }
    final synced = await cache.syncPendingWrites();
    expect(synced, 0);
    final pending = await cache.store.pendingWrites();
    expect(pending.single.attempts, 1);
    expect(pending.single.lastError, isNotNull);
  });

  test('clear removes all cached entries', () async {
    adapter.payloads['/api/jobs'] = [
      {'id': '1'},
    ];
    await cache.readList('/api/jobs');
    await cache.clear();
    adapter.offline = true;
    await expectLater(cache.readList('/api/jobs'), throwsA(isA<DioException>()));
  });
}
