// Drift database for offline-first caching of read-only catalogue data and a
// durable queue for writes attempted while offline.
import 'dart:io';

import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

part 'app_database.g.dart';

/// Generic JSON cache entry. `cachedAt`/`expiresAt` are epoch milliseconds.
@DataClassName('CachedEntry')
class CachedEntries extends Table {
  TextColumn get key => text()();
  TextColumn get payload => text()();
  IntColumn get cachedAt => integer()();
  IntColumn get expiresAt => integer()();

  @override
  Set<Column> get primaryKey => {key};
}

/// A mutation (POST/PATCH/DELETE) that failed while offline and must be replayed.
@DataClassName('PendingWrite')
class PendingWrites extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get method => text()();
  TextColumn get path => text()();
  TextColumn get body => text().nullable()();
  IntColumn get createdAt => integer()();
  IntColumn get attempts => integer().withDefault(const Constant(0))();
  TextColumn get lastError => text().nullable()();
}

@DriftDatabase(tables: [CachedEntries, PendingWrites])
class AppDatabase extends _$AppDatabase {
  AppDatabase() : super(_open());

  /// Used by widget tests with an in-memory executor.
  AppDatabase.forTesting(super.executor);

  @override
  int get schemaVersion => 1;

  Future<CachedEntry?> readCache(String key) =>
      (select(cachedEntries)..where((t) => t.key.equals(key))).getSingleOrNull();

  Future<void> writeCache(String key, String payload, Duration ttl) async {
    final now = DateTime.now().millisecondsSinceEpoch;
    await into(cachedEntries).insert(
      CachedEntriesCompanion.insert(
        key: key,
        payload: payload,
        cachedAt: now,
        expiresAt: now + ttl.inMilliseconds,
      ),
      mode: InsertMode.insertOrReplace,
    );
  }

  Future<void> clearCache([String? key]) {
    final query = delete(cachedEntries);
    if (key != null) query.where((t) => t.key.equals(key));
    return query.go();
  }

  Future<int> enqueueWrite(String method, String path, String? body) =>
      into(pendingWrites).insert(PendingWritesCompanion.insert(
        method: method,
        path: path,
        body: Value(body),
        createdAt: DateTime.now().millisecondsSinceEpoch,
      ));

  Future<List<PendingWrite>> listPendingWrites() =>
      (select(pendingWrites)..orderBy([(t) => OrderingTerm.asc(t.id)])).get();

  Future<void> markWrite(int id, {String? error}) async {
    final entry = await (select(pendingWrites)..where((t) => t.id.equals(id))).getSingleOrNull();
    if (entry == null) return;
    if (error == null) {
      await (delete(pendingWrites)..where((t) => t.id.equals(id))).go();
    } else {
      await (update(pendingWrites)..where((t) => t.id.equals(id))).write(
        PendingWritesCompanion(
          attempts: Value(entry.attempts + 1),
          lastError: Value(error),
        ),
      );
    }
  }

  Future<int> get pendingWriteCount =>
      (select(pendingWrites)..limit(1)).get().then((rows) => rows.length);
}

LazyDatabase _open() {
  return LazyDatabase(() async {
    final dir = await getApplicationDocumentsDirectory();
    final file = File(p.join(dir.path, 'uniqalbi_offline.sqlite'));
    return NativeDatabase.createInBackground(file);
  });
}
