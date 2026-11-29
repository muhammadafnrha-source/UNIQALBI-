// Fallback used when neither dart.library.io nor dart.library.html is present.
import 'memory_offline_store.dart';
import 'offline_store.dart';

export 'offline_store.dart';

OfflineStore createOfflineStore() => MemoryOfflineStore();
