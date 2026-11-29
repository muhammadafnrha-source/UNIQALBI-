// Shared test doubles: an API client that returns empty lists without network.
import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:uniqalbi_api_client/api_client.dart';
import 'package:uniqalbi_student_app/data/local/memory_offline_store.dart';
import 'package:uniqalbi_student_app/data/local/offline_cache.dart';

class EmptyListAdapter implements HttpClientAdapter {
  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    return ResponseBody.fromString(
      jsonEncode({'data': []}),
      200,
      headers: {Headers.contentTypeHeader: [Headers.jsonContentType]},
    );
  }

  @override
  void close({bool force = false}) {}
}

OfflineCache emptyOfflineCache() {
  final api = ApiClient(baseUrl: 'http://test', tokenProvider: () async => null);
  api.dio.httpClientAdapter = EmptyListAdapter();
  return OfflineCache(store: MemoryOfflineStore(), api: api);
}
