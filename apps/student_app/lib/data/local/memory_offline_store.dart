// Session-only fallback for platforms without dart:ffi (web).
import 'offline_store.dart';

class MemoryOfflineStore implements OfflineStore {
  final Map<String, CachedEntryRow> _cache = {};
  final Map<int, PendingWriteRow> _writes = {};
  int _nextId = 1;

  @override
  Future<CachedEntryRow?> readCache(String key) async => _cache[key];

  @override
  Future<void> writeCache(String key, String payload, Duration ttl) async {
    final now = DateTime.now().millisecondsSinceEpoch;
    _cache[key] = CachedEntryRow(
      key: key,
      payload: payload,
      cachedAt: now,
      expiresAt: now + ttl.inMilliseconds,
    );
  }

  @override
  Future<void> clearCache([String? key]) async {
    if (key == null) {
      _cache.clear();
    } else {
      _cache.remove(key);
    }
  }

  @override
  Future<int> enqueueWrite(String method, String path, String? body) async {
    final id = _nextId++;
    _writes[id] = PendingWriteRow(
      id: id,
      method: method,
      path: path,
      body: body,
      createdAt: DateTime.now().millisecondsSinceEpoch,
      attempts: 0,
    );
    return id;
  }

  @override
  Future<List<PendingWriteRow>> pendingWrites() async =>
      _writes.values.toList()..sort((a, b) => a.id.compareTo(b.id));

  @override
  Future<void> markWrite(int id, {String? error}) async {
    final entry = _writes[id];
    if (entry == null) return;
    if (error == null) {
      _writes.remove(id);
    } else {
      _writes[id] = PendingWriteRow(
        id: entry.id,
        method: entry.method,
        path: entry.path,
        body: entry.body,
        createdAt: entry.createdAt,
        attempts: entry.attempts + 1,
        lastError: error,
      );
    }
  }

  @override
  Future<void> close() async {
    _cache.clear();
    _writes.clear();
  }
}
