// Web store factory (dart.library.html) — dart:ffi is unavailable on web.
import 'memory_offline_store.dart';
import 'offline_store.dart';

export 'offline_store.dart';

OfflineStore createOfflineStore() => MemoryOfflineStore();
