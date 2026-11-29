// Riverpod providers for offline storage and automatic write sync.
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'store_stub.dart'
    if (dart.library.io) 'store_io.dart'
    if (dart.library.html) 'store_web.dart';
import 'offline_cache.dart';
import '../../services/api_client_provider.dart';

final offlineStoreProvider = Provider<OfflineStore>((ref) {
  final store = createOfflineStore();
  ref.onDispose(() => store.close());
  return store;
});

final offlineCacheProvider = Provider<OfflineCache>((ref) {
  return OfflineCache(
    store: ref.watch(offlineStoreProvider),
    api: ref.watch(apiClientProvider),
  );
});
