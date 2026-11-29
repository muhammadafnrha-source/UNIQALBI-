// apps/student_app/lib/services/food_service.dart
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uniqalbi_api_client/api_client.dart';
import '../data/local/cache_providers.dart';
import '../data/local/offline_cache.dart';

final foodServiceProvider = Provider<FoodService>((ref) {
  return FoodService(ref.watch(offlineCacheProvider));
});

class FoodService {
  final OfflineCache _cache;
  FoodService(this._cache);

  Future<List<Map<String, dynamic>>> getVendors({String? universityId, String? type}) => _cache.readList(
        Endpoints.foodVendors,
        query: {
          if (universityId != null) 'universityId': universityId,
          if (type != null) 'type': type,
        },
      );

  Future<List<Map<String, dynamic>>> getItems({String? vendorId, String? categoryId}) => _cache.readList(
        Endpoints.foodItems,
        query: {
          if (vendorId != null) 'vendorId': vendorId,
          if (categoryId != null) 'categoryId': categoryId,
        },
      );

  Future<Map<String, dynamic>> createOrder(Map<String, dynamic> orderData) async {
    try {
      return await _cache.write('POST', Endpoints.foodOrders, body: orderData);
    } on WriteQueuedException catch (e) {
      return {'queued': true, 'queueId': e.queueId};
    }
  }

  Future<List<Map<String, dynamic>>> getOrders() => _cache.readList(Endpoints.foodOrders);

  Future<void> cancelOrder(String id) async {
    try {
      await _cache.write('POST', '/api/food/orders/$id/cancel');
    } on WriteQueuedException {
      // Queued for sync when connectivity returns.
    }
  }
}
