// Cache-aside repository: serve fresh cache, refresh in background, fall back
// to stale cache when the network is unavailable, and queue offline writes.
import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:uniqalbi_api_client/api_client.dart';

import 'offline_store.dart';

/// Thrown when a write is queued for later sync instead of being sent now.
class WriteQueuedException implements Exception {
  final int queueId;
  const WriteQueuedException(this.queueId);
  @override
  String toString() => 'WriteQueuedException(queueId: $queueId)';
}

class OfflineCache {
  final OfflineStore store;
  final ApiClient api;

  OfflineCache({required this.store, required this.api});

  String cacheKey(String path, Map<String, dynamic>? query) {
    final entries = query?.entries.toList() ?? <MapEntry<String, dynamic>>[];
    final q = entries..sort((a, b) => a.key.compareTo(b.key));
    return '$path?${q.map((e) => '${e.key}=${e.value}').join('&')}';
  }

  static bool _isNetworkError(Object error) {
    if (error is! DioException) return false;
    return error.type == DioExceptionType.connectionTimeout ||
        error.type == DioExceptionType.sendTimeout ||
        error.type == DioExceptionType.receiveTimeout ||
        error.type == DioExceptionType.connectionError ||
        error.response == null;
  }

  /// Return a cached list for [path]. Serves stale data on network failure.
  /// [maxAge] controls when a background refresh is triggered.
  Future<List<Map<String, dynamic>>> readList(
    String path, {
    Map<String, dynamic>? query,
    Duration maxAge = const Duration(minutes: 10),
  }) async {
    final key = cacheKey(path, query);
    final cached = await store.readCache(key);
    final now = DateTime.now().millisecondsSinceEpoch;
    final fresh = cached != null && cached.expiresAt > now;

    if (fresh) return _decodeList(cached.payload);

    try {
      final res = await api.get(path, queryParameters: query);
      final raw = (res.data as Map)['data'] as List? ?? const [];
      final rows = raw
          .whereType<Map>()
          .map((e) => Map<String, dynamic>.from(e))
          .toList();
      await store.writeCache(key, jsonEncode(rows), maxAge);
      return rows;
    } catch (e) {
      if (cached != null && _isNetworkError(e)) {
        debugPrint('Offline: serving stale cache for $key');
        return _decodeList(cached.payload);
      }
      rethrow;
    }
  }

  List<Map<String, dynamic>> _decodeList(String payload) {
    try {
      final decoded = jsonDecode(payload) as List;
      return decoded
          .whereType<Map>()
          .map((e) => Map<String, dynamic>.from(e))
          .toList();
    } catch (_) {
      return const [];
    }
  }

  /// Send a mutation. If the device is offline, persist it for later replay.
  Future<Map<String, dynamic>> write(
    String method,
    String path, {
    Map<String, dynamic>? body,
  }) async {
    try {
      final res = switch (method.toUpperCase()) {
        'POST' => await api.post(path, data: body),
        'PATCH' => await api.patch(path, data: body),
        'DELETE' => await api.delete(path),
        _ => throw ArgumentError('Unsupported method: $method'),
      };
      // A successful write invalidates cached lists.
      await store.clearCache();
      final envelope = (res.data as Map?)?.cast<String, dynamic>() ?? const {};
      return (envelope['data'] as Map?)?.cast<String, dynamic>() ?? envelope;
    } on DioException catch (e) {
      if (!_isNetworkError(e)) rethrow;
      final id = await store.enqueueWrite(
        method.toUpperCase(),
        path,
        body == null ? null : jsonEncode(body),
      );
      debugPrint('Offline: queued $method $path as write #$id');
      throw WriteQueuedException(id);
    }
  }

  /// Replay all queued writes in order. Returns the number successfully sent.
  Future<int> syncPendingWrites() async {
    final pending = await store.pendingWrites();
    var sent = 0;
    for (final item in pending) {
      try {
        final body = item.body == null ? null : jsonDecode(item.body!);
        switch (item.method) {
          case 'POST':
            await api.post(item.path, data: body);
          case 'PATCH':
            await api.patch(item.path, data: body);
          case 'DELETE':
            await api.delete(item.path);
        }
        await store.markWrite(item.id);
        sent++;
      } catch (e) {
        await store.markWrite(item.id, error: '$e');
      }
    }
    if (sent > 0) await store.clearCache();
    return sent;
  }

  Future<void> clear() => store.clearCache();
}
