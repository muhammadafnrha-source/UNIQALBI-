// apps/student_app/lib/services/healthcare_service.dart
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../data/local/cache_providers.dart';
import '../data/local/offline_cache.dart';

final healthcareServiceProvider = Provider<HealthcareService>((ref) {
  return HealthcareService(ref.watch(offlineCacheProvider));
});

final healthcareProvidersProvider = FutureProvider<List<Map<String, dynamic>>>((ref) {
  return ref.watch(healthcareServiceProvider).getProviders();
});

class HealthcareService {
  final OfflineCache _cache;
  HealthcareService(this._cache);

  Future<List<Map<String, dynamic>>> getProviders() => _cache.readList('/api/healthcare/providers');

  Future<List<Map<String, dynamic>>> getListings() => _cache.readList('/api/healthcare/listings');

  Future<Map<String, dynamic>> createAppointment(Map<String, dynamic> data) async {
    try {
      return await _cache.write('POST', '/api/healthcare/appointments', body: data);
    } on WriteQueuedException catch (e) {
      return {'queued': true, 'queueId': e.queueId};
    }
  }
}
