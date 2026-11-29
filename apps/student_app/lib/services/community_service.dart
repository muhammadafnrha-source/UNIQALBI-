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

  /// University scope is always enforced by the Worker; the client supplies
  /// the selected university so an author cannot silently post to "global".
  Future<Map<String, dynamic>> createPost({
    required String content,
    required String universityId,
    String scope = 'university',
    List<String>? mediaUrls,
  }) async {
    try {
      return await _cache.write('POST', '/api/community/posts', body: {
        'content': content,
        'scope': scope,
        'universityId': universityId,
        if (mediaUrls != null && mediaUrls.isNotEmpty) 'mediaUrls': List<String>.from(mediaUrls),
      });
    } on WriteQueuedException catch (e) {
      return {'queued': true, 'queueId': e.queueId};
    }
  }

  /// The Worker route is a toggle backed by `community_reactions`, so the same
  /// call both likes and unlikes. The server returns the authoritative state.
  Future<void> likePost(String id) async {
    try {
      await _cache.write('POST', '/api/community/posts/$id/like');
    } on WriteQueuedException {
      // Queued for sync when connectivity returns.
    }
  }

  Future<Map<String, dynamic>> addComment(String postId, String content) async {
    try {
      return await _cache.write('POST', '/api/community/posts/$postId/comments', body: {'content': content});
    } on WriteQueuedException catch (e) {
      return {'queued': true, 'queueId': e.queueId};
    }
  }

  /// Reactions are written through the Worker so the server stays authoritative
  /// for author/university validation. The generic `/reactions` route is not
  /// present in the current Worker build; it is reported as a backend gap.
  Future<void> react(String postId, String reaction, {required bool active}) async {
    try {
      await _cache.write('POST', '/api/community/posts/$postId/reactions', body: {
        'reaction': reaction,
        'active': active,
      });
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
