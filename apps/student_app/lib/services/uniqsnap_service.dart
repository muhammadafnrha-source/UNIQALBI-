// apps/student_app/lib/services/uniqsnap_service.dart
import 'dart:typed_data';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:dio/dio.dart';
import 'package:flutter/painting.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uniqalbi_api_client/api_client.dart';

import 'api_client_provider.dart';

final uniqsnapServiceProvider = Provider<UniqSnapService>((ref) {
  return UniqSnapService(ref.watch(apiClientProvider));
});

/// The Worker returns 409 when the current user already owns a view document.
/// The UI treats this as "already seen" instead of an error.
class UniqSnapAlreadyViewedException implements Exception {
  const UniqSnapAlreadyViewedException();

  @override
  String toString() => 'You already viewed this snap.';
}

/// Kept only for backwards compatibility with older cached data. UniqSnap is
/// university-scoped and no longer has a recipient picker.
class UniqSnapUser {
  final String id;
  final String displayName;
  final String email;
  final String? photoUrl;
  const UniqSnapUser({required this.id, required this.displayName, required this.email, this.photoUrl});

  factory UniqSnapUser.fromJson(Map<String, dynamic> json) => UniqSnapUser(
        id: '${json['id'] ?? ''}',
        displayName: '${json['displayName'] ?? ''}',
        email: '${json['email'] ?? ''}',
        photoUrl: json['photoUrl'] as String?,
      );
}

class UniqSnapService {
  final ApiClient _client;
  UniqSnapService(this._client);

  @Deprecated('UniqSnap posts to the university feed; recipient search is retired.')
  Future<List<UniqSnapUser>> searchUsers(String query) async => const <UniqSnapUser>[];

  @Deprecated('UniqSnap posts to the university feed; recent recipients are retired.')
  Future<List<UniqSnapUser>> recentRecipients() async => const <UniqSnapUser>[];

  /// Current posting window and the caller's remaining quota.
  Future<Map<String, dynamic>> windowStatus() async {
    final res = await _client.get('/api/uniqsnap/window-status');
    final data = (res.data as Map?)?['data'];
    return data is Map ? Map<String, dynamic>.from(data) : <String, dynamic>{};
  }

  /// University-scoped active stories exposed by the Worker feed endpoint.
  Future<List<Map<String, dynamic>>> feed() async {
    final res = await _client.get('/api/uniqsnap/feed');
    return _mapList(res.data);
  }

  /// Compatibility alias: the Worker now serves the same payload at both paths.
  Future<List<Map<String, dynamic>>> getInbox() => feed();

  Future<Map<String, dynamic>> requestUploadAuth({
    required String mediaType,
    required int sizeBytes,
    required String mimeType,
    int? durationSec,
  }) async {
    final res = await _client.post('/api/uniqsnap/upload-auth', data: <String, dynamic>{
      'mediaType': mediaType,
      'sizeBytes': sizeBytes,
      'mimeType': mimeType,
      if (durationSec != null) 'durationSec': durationSec,
    });
    return _mapData(res.data);
  }

  /// Upload raw bytes directly to the presigned R2 URL (works on web and mobile).
  /// `skipAuth` makes the auth interceptor strip the Firebase token, and the
  /// signed `Content-Type` must equal the MIME type sent to upload-auth.
  Future<void> uploadBytes(
    String uploadUrl,
    Uint8List bytes,
    String mimeType, {
    void Function(int sent, int total)? onSendProgress,
  }) async {
    await _client.dio.put(
      uploadUrl,
      data: bytes,
      options: Options(
        contentType: mimeType,
        headers: {'Content-Type': mimeType},
        extra: const {'skipAuth': true},
      ),
      onSendProgress: onSendProgress,
    );
  }

  Future<Map<String, dynamic>> createSnap({
    required String snapId,
    required String key,
    required String mediaType,
    required int sizeBytes,
    String? thumbnailKey,
    int? durationSec,
  }) async {
    final res = await _client.post('/api/uniqsnap', data: <String, dynamic>{
      'snapId': snapId,
      'key': key,
      'mediaType': mediaType,
      'sizeBytes': sizeBytes,
      if (thumbnailKey != null) 'thumbnailKey': thumbnailKey,
      if (durationSec != null) 'durationSec': durationSec,
    });
    return _mapData(res.data);
  }

  Future<Map<String, dynamic>> openSnap(String id) async {
    try {
      final res = await _client.post('/api/uniqsnap/$id/open');
      return _mapData(res.data);
    } on DioException catch (error) {
      if (error.response?.statusCode == 409) {
        throw const UniqSnapAlreadyViewedException();
      }
      rethrow;
    }
  }

  Future<void> viewEnd(String id, String sessionId) async {
    await _client.post('/api/uniqsnap/$id/view-end', data: {'sessionId': sessionId});
  }

  Future<void> reportSnap(String id, String reason) async {
    await _client.post('/api/uniqsnap/$id/report', data: {'reason': reason});
  }

  /// Fallback for tenants whose Firestore rules/indexes reject the
  /// `uniqsnap_views` collection query. Deterministic document ids avoid a
  /// composite index and keep the read count equal to the visible snap count.
  Future<Set<String>> viewedSnapIds(String viewerId, Iterable<String> snapIds) async {
    if (viewerId.isEmpty) return const <String>{};
    final ids = snapIds.where((id) => id.isNotEmpty).toSet();
    final viewed = <String>{};
    for (final snapId in ids) {
      try {
        final doc = await FirebaseFirestore.instance
            .collection('uniqsnap_views')
            .doc('${snapId}_$viewerId')
            .get();
        if (doc.exists) viewed.add(snapId);
      } catch (_) {
        // A single unreadable view doc must not hide the whole story tray.
      }
    }
    return viewed;
  }

  /// Signed media URLs must not outlive a one-time view. Evict the decoded
  /// image immediately after the session ends so a later rebuild cannot show
  /// the snap from memory.
  void evictViewedMedia(String url) {
    if (url.isEmpty) return;
    imageCache.evict(NetworkImage(url));
  }

  Map<String, dynamic> _mapData(Object? body) {
    final data = (body as Map?)?['data'];
    return data is Map ? Map<String, dynamic>.from(data) : <String, dynamic>{};
  }

  List<Map<String, dynamic>> _mapList(Object? body) {
    final data = (body as Map?)?['data'];
    if (data is! Iterable) return const <Map<String, dynamic>>[];
    return data
        .whereType<Map>()
        .map((entry) => Map<String, dynamic>.from(entry))
        .toList(growable: false);
  }
}
