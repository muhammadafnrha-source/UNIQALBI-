// Public coming-soon content and Worker-backed waitlist registration.
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uniqalbi_api_client/api_client.dart';

import '../data/local/cache_providers.dart';
import '../data/local/offline_cache.dart';
import '../utils/app_helpers.dart';
import 'api_client_provider.dart';
import 'worker_data.dart';

final comingSoonServiceProvider = Provider<ComingSoonService>((ref) {
  return ComingSoonService(
    ref.watch(apiClientProvider),
    ref.watch(offlineCacheProvider),
  );
});

final comingSoonPageProvider =
    FutureProvider.family<Map<String, dynamic>, String>((ref, key) {
  return ref.watch(comingSoonServiceProvider).getPage(key);
});

class ComingSoonService {
  ComingSoonService(this._api, this._cache);

  final ApiClient _api;
  final OfflineCache _cache;

  /// The public worker returns either a default map or a raw Firestore REST
  /// document. `workerDoc` normalises both shapes for the screen.
  Future<Map<String, dynamic>> getPage(String key) async {
    final response = await _api.get('/coming-soon/${Uri.encodeComponent(key)}');
    final payload = (response.data as Map?)?['data'];
    if (payload is! Map) {
      return <String, dynamic>{'key': key, 'title': _titleFor(key), 'description': 'Coming soon', 'enabled': true};
    }
    final page = workerDoc(payload);
    return <String, dynamic>{
      'key': key,
      'title': '${page['title'] ?? _titleFor(key)}',
      'description': '${page['description'] ?? 'Coming soon'}',
      'imageUrl': '${page['imageUrl'] ?? ''}',
      'enabled': page['enabled'] ?? true,
    };
  }

  /// Waitlist writes go through the Worker even though the route is public, so
  /// the service account is the only writer of `coming_soon_waitlists`.
  Future<Map<String, dynamic>> joinWaitlist({
    required String serviceKey,
    required String email,
  }) async {
    try {
      return await _cache.write(
        'POST',
        '/coming-soon/${Uri.encodeComponent(serviceKey)}/waitlist',
        body: waitlistPayload(serviceKey: serviceKey, email: email),
      );
    } on WriteQueuedException catch (e) {
      return <String, dynamic>{'queued': true, 'queueId': e.queueId};
    }
  }

  String _titleFor(String key) {
    switch (key) {
      case 'kalbi_ai':
        return 'Kalbi AI';
      case 'drone_delivery':
        return 'Drone Delivery';
      default:
        return key.replaceAll('_', ' ').trim().isEmpty
            ? 'Coming Soon'
            : key.split('_').map((word) => word.isEmpty ? word : word[0].toUpperCase() + word.substring(1)).join(' ');
    }
  }
}
