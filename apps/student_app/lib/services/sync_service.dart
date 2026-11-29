// Replays queued offline writes whenever connectivity is restored.
import 'dart:async';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../data/local/cache_providers.dart';
import '../data/local/offline_cache.dart';

final syncServiceProvider = Provider<SyncService>((ref) {
  final service = SyncService(ref.watch(offlineCacheProvider));
  ref.onDispose(service.dispose);
  service.start();
  return service;
});

class SyncService {
  final OfflineCache _cache;
  StreamSubscription<List<ConnectivityResult>>? _subscription;

  SyncService(this._cache);

  void start() {
    // Attempt once on startup, then on every connectivity change.
    _flush();
    _subscription = Connectivity().onConnectivityChanged.listen((results) {
      if (results.any((r) => r != ConnectivityResult.none)) _flush();
    });
  }

  Future<void> _flush() async {
    try {
      await _cache.syncPendingWrites();
    } catch (_) {
      // A later connectivity event or app launch will retry.
    }
  }

  void dispose() => _subscription?.cancel();
}
