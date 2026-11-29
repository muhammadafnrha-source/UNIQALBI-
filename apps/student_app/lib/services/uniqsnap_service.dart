// apps/student_app/lib/services/uniqsnap_service.dart
import 'dart:typed_data';
import 'package:dio/dio.dart';
import 'package:flutter/painting.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uniqalbi_api_client/api_client.dart';
import 'api_client_provider.dart';

final uniqsnapServiceProvider = Provider<UniqSnapService>((ref) {
  return UniqSnapService(ref.watch(apiClientProvider));
});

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

  /// Search potential recipients (server-side, tenant-safe).
  Future<List<UniqSnapUser>> searchUsers(String query) async {
    if (query.trim().length < 2) return const [];
    final res = await _client.get('/api/me/search', queryParameters: {'q': query.trim()});
    final data = res.data as Map<String, dynamic>;
    return ((data['data'] as List?) ?? const [])
        .whereType<Map>()
        .map((e) => UniqSnapUser.fromJson(Map<String, dynamic>.from(e)))
        .toList();
  }

  /// Recent recipients derived from snaps the current user sent.
  Future<List<UniqSnapUser>> recentRecipients() async {
    final res = await _client.get('/api/uniqsnap/sent');
    final data = res.data as Map<String, dynamic>;
    return ((data['data'] as List?) ?? const [])
        .whereType<Map>()
        .map((e) {
          final m = Map<String, dynamic>.from(e);
          return UniqSnapUser(
            id: '${m['recipientId'] ?? ''}',
            displayName: '${m['displayName'] ?? m['recipientId'] ?? ''}',
            email: '',
          );
        })
        .where((u) => u.id.isNotEmpty)
        .toList();
  }

  Future<Map<String, dynamic>> requestUploadAuth({
    required String mediaType,
    required int sizeBytes,
    required String recipientId,
    required String mimeType,
    int? durationSec,
  }) async {
    final res = await _client.post('/api/uniqsnap/upload-auth', data: {
      'mediaType': mediaType,
      'sizeBytes': sizeBytes,
      'recipientId': recipientId,
      'mimeType': mimeType,
      if (durationSec != null) 'durationSec': durationSec,
    });
    return (res.data as Map<String, dynamic>)['data'] as Map<String, dynamic>;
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
    required String recipientId,
    required String mediaType,
    required int sizeBytes,
    String? thumbnailKey,
    int? durationSec,
  }) async {
    final res = await _client.post('/api/uniqsnap', data: {
      'snapId': snapId,
      'key': key,
      'recipientId': recipientId,
      'mediaType': mediaType,
      'sizeBytes': sizeBytes,
      if (thumbnailKey != null) 'thumbnailKey': thumbnailKey,
      if (durationSec != null) 'durationSec': durationSec,
    });
    return (res.data as Map<String, dynamic>)['data'] as Map<String, dynamic>;
  }

  Future<List<Map<String, dynamic>>> getInbox() async {
    final res = await _client.get('/api/uniqsnap/inbox');
    final data = res.data as Map<String, dynamic>;
    return ((data['data'] as List?) ?? const []).whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList();
  }

  Future<Map<String, dynamic>> openSnap(String id) async {
    final res = await _client.post('/api/uniqsnap/$id/open');
    return (res.data as Map<String, dynamic>)['data'] as Map<String, dynamic>;
  }

  Future<void> viewEnd(String id, String sessionId) async {
    await _client.post('/api/uniqsnap/$id/view-end', data: {'sessionId': sessionId});
  }

  Future<void> reportSnap(String id, String reason) async {
    await _client.post('/api/uniqsnap/$id/report', data: {'reason': reason});
  }

  /// Signed media URLs must not outlive a one-time view. Evict the decoded
  /// image immediately after the session ends so a later rebuild cannot show
  /// the snap from memory.
  void evictViewedMedia(String url) {
    if (url.isEmpty) return;
    imageCache.evict(NetworkImage(url));
  }
}
