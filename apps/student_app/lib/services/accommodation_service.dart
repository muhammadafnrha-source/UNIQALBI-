// apps/student_app/lib/services/accommodation_service.dart
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../data/local/cache_providers.dart';
import '../data/local/offline_cache.dart';

final accommodationServiceProvider = Provider<AccommodationService>((ref) {
  return AccommodationService(ref.watch(offlineCacheProvider));
});

class AccommodationService {
  final OfflineCache _cache;
  AccommodationService(this._cache);

  Future<List<Map<String, dynamic>>> getListings({String? universityId, String? type}) => _cache.readList(
        '/api/accommodation/listings',
        query: {
          if (universityId != null) 'universityId': universityId,
          if (type != null) 'type': type,
        },
      );

  Future<Map<String, dynamic>> createRequest(Map<String, dynamic> data) async {
    try {
      return await _cache.write('POST', '/api/accommodation/requests', body: data);
    } on WriteQueuedException catch (e) {
      return {'queued': true, 'queueId': e.queueId};
    }
  }
}
