// apps/student_app/lib/services/community_service.dart
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../data/local/cache_providers.dart';
import '../data/local/offline_cache.dart';

final communityServiceProvider = Provider<CommunityService>((ref) {
  return CommunityService(ref.watch(offlineCacheProvider));
});

class CommunityService {
  final OfflineCache _cache;
  CommunityService(this._cache);

  Future<List<Map<String, dynamic>>> getFeed({String scope = 'global', String? universityId}) => _cache.readList(
        '/api/community/feed',
        query: {'scope': scope, if (universityId != null) 'universityId': universityId},
      );

  Future<Map<String, dynamic>> createPost(Map<String, dynamic> data) async {
    try {
      return await _cache.write('POST', '/api/community/posts', body: data);
    } on WriteQueuedException catch (e) {
      return {'queued': true, 'queueId': e.queueId};
    }
  }

  Future<void> likePost(String id) async {
    try {
      await _cache.write('POST', '/api/community/posts/$id/like');
    } on WriteQueuedException {
      // Queued for sync when connectivity returns.
    }
  }

  Future<void> report(String targetType, String targetId, String reason) async {
    try {
      await _cache.write('POST', '/api/community/reports', body: {
        'targetType': targetType,
        'targetId': targetId,
        'reason': reason,
      });
    } on WriteQueuedException {
      // Queued for sync when connectivity returns.
    }
  }
}
