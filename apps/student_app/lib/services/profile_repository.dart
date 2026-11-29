// Profile mutations are always routed through the Worker. Uploads use the
// strict profiles/{uid}/... prefix validated server-side.
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uniqalbi_api_client/api_client.dart';

import 'api_client_provider.dart';
import '../utils/app_helpers.dart';

class ProfileRepository {
  ProfileRepository(this._api);

  final ApiClient _api;

  Future<void> updateProfile(String uid, {
    String? displayName,
    String? phone,
    String? photoUrl,
    bool removePhoto = false,
  }) async {
    final data = <String, dynamic>{};
    if (displayName != null) data['displayName'] = displayName;
    if (phone != null) data['phone'] = phone;
    if (removePhoto) {
      data['photoUrl'] = null;
    } else if (photoUrl != null) {
      data['photoUrl'] = photoUrl;
    }
    if (data.isEmpty) return;
    await _api.patch('/api/me', data: data);
  }

  /// Returns the stable URL to store in `users/{uid}.photoUrl`. The Worker's
  /// `publicUrl` is authoritative and is always preferred; a configured CDN
  /// base and a signed URL are only deployment fallbacks.
  Future<String> uploadAvatar(
    String uid,
    Uint8List bytes,
    String mimeType, {
    void Function(int sent, int total)? onSendProgress,
  }) async {
    final key = profileUploadKey(uid, extensionForMime(mimeType));
    final authResponse = await _api.post('/api/storage/upload-auth', data: {
      'bucket': 'public',
      'key': key,
      'contentType': mimeType,
      'sizeBytes': bytes.length,
    });
    final payload = (authResponse.data as Map?)?['data'] as Map? ?? const {};
    final uploadUrl = uploadUrlFrom(payload) ?? '';
    if (uploadUrl.isEmpty) throw StateError('Upload URL missing from upload-auth response');
    try {
      // Presigned R2 URLs must never receive the Firebase token.
      await _api.dio.put(
        uploadUrl,
        data: bytes,
        options: Options(contentType: mimeType, extra: const {'skipAuth': true}),
        onSendProgress: onSendProgress,
      );
    } on DioException catch (e) {
      throw StateError(
        'Avatar upload failed (${e.response?.statusCode ?? 0}): ${e.message ?? 'network error'}',
      );
    }

    final publicUrl = uploadPublicUrl(payload);
    if (publicUrl != null) return publicUrl;

    const publicBase = String.fromEnvironment('PUBLIC_ASSETS_BASE_URL');
    if (publicBase.isNotEmpty) {
      return '${publicBase.replaceAll(RegExp(r'/+$'), '')}/$key';
    }
    final signed = await _api.get('/api/storage/signed-url', queryParameters: {
      'bucket': 'public',
      'key': key,
    });
    final url = (signed.data as Map?)?['data']?['url'] as String? ?? '';
    if (url.isEmpty) throw StateError('Public URL missing');
    return url;
  }

  Future<void> requestDeletion() async {
    await _api.post('/api/me/delete-request');
  }
}

final profileRepositoryProvider = Provider<ProfileRepository>((ref) {
  return ProfileRepository(ref.watch(apiClientProvider));
});
