// Native store factory (dart.library.io).
import 'app_database.dart';
import 'drift_offline_store.dart';
import 'offline_store.dart';

export 'offline_store.dart';

OfflineStore createOfflineStore() => DriftOfflineStore(AppDatabase());
