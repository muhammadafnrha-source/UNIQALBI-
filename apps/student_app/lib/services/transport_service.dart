// apps/student_app/lib/services/transport_service.dart
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../data/local/cache_providers.dart';
import '../data/local/offline_cache.dart';

final transportServiceProvider = Provider<TransportService>((ref) {
  return TransportService(ref.watch(offlineCacheProvider));
});

final transportSchedulesProvider = FutureProvider<List<Map<String, dynamic>>>((ref) {
  return ref.watch(transportServiceProvider).getSchedules();
});

final transportBookingsProvider = FutureProvider<List<Map<String, dynamic>>>((ref) {
  return ref.watch(transportServiceProvider).getBookings();
});

class TransportService {
  final OfflineCache _cache;
  TransportService(this._cache);

  Future<List<Map<String, dynamic>>> getRoutes() => _cache.readList('/api/transport/routes');

  Future<List<Map<String, dynamic>>> getSchedules({String? routeId}) => _cache.readList(
        '/api/transport/schedules',
        query: routeId != null ? {'routeId': routeId} : null,
      );

  Future<Map<String, dynamic>> createBooking(Map<String, dynamic> data) async {
    try {
      return await _cache.write('POST', '/api/transport/bookings', body: data);
    } on WriteQueuedException catch (e) {
      return {'queued': true, 'queueId': e.queueId};
    }
  }

  Future<List<Map<String, dynamic>>> getBookings() => _cache.readList('/api/transport/bookings');

  Future<void> cancelBooking(String id) async {
    try {
      await _cache.write('POST', '/api/transport/bookings/${Uri.encodeComponent(id)}/cancel');
    } on WriteQueuedException {
      // Queued for sync when connectivity returns.
    }
  }
}
