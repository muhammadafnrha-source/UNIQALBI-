// Platform-agnostic contract for the offline cache. Native uses Drift/SQLite;
// web falls back to a session store because dart:ffi is unavailable there.
class CachedEntryRow {
  final String key;
  final String payload;
  final int cachedAt;
  final int expiresAt;
  const CachedEntryRow({
    required this.key,
    required this.payload,
    required this.cachedAt,
    required this.expiresAt,
  });
}

class PendingWriteRow {
  final int id;
  final String method;
  final String path;
  final String? body;
  final int createdAt;
  final int attempts;
  final String? lastError;
  const PendingWriteRow({
    required this.id,
    required this.method,
    required this.path,
    this.body,
    required this.createdAt,
    required this.attempts,
    this.lastError,
  });
}

abstract class OfflineStore {
  Future<CachedEntryRow?> readCache(String key);
  Future<void> writeCache(String key, String payload, Duration ttl);
  Future<void> clearCache([String? key]);
  Future<int> enqueueWrite(String method, String path, String? body);
  Future<List<PendingWriteRow>> pendingWrites();
  Future<void> markWrite(int id, {String? error});
  Future<void> close();
}
