// Native implementation backed by the Drift database.
import 'app_database.dart';
import 'offline_store.dart';

class DriftOfflineStore implements OfflineStore {
  final AppDatabase _db;
  DriftOfflineStore(this._db);

  @override
  Future<CachedEntryRow?> readCache(String key) async {
    final e = await _db.readCache(key);
    if (e == null) return null;
    return CachedEntryRow(
      key: e.key,
      payload: e.payload,
      cachedAt: e.cachedAt,
      expiresAt: e.expiresAt,
    );
  }

  @override
  Future<void> writeCache(String key, String payload, Duration ttl) =>
      _db.writeCache(key, payload, ttl);

  @override
  Future<void> clearCache([String? key]) => _db.clearCache(key);

  @override
  Future<int> enqueueWrite(String method, String path, String? body) =>
      _db.enqueueWrite(method, path, body);

  @override
  Future<List<PendingWriteRow>> pendingWrites() async {
    final rows = await _db.listPendingWrites();
    return rows
        .map((r) => PendingWriteRow(
              id: r.id,
              method: r.method,
              path: r.path,
              body: r.body,
              createdAt: r.createdAt,
              attempts: r.attempts,
              lastError: r.lastError,
            ))
        .toList();
  }

  @override
  Future<void> markWrite(int id, {String? error}) =>
      _db.markWrite(id, error: error);

  @override
  Future<void> close() => _db.close();
}
