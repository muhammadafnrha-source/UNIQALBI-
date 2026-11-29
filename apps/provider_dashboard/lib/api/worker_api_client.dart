// Thin, authenticated client for the Cloudflare Worker. Every privileged
// mutation goes through here; the Flutter client never writes provider docs or
// listing moderation fields directly to Firestore.
import 'dart:math';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:uniqalbi_api_client/api_client.dart';
import 'package:uniqalbi_core/core.dart';
import 'package:uniqalbi_shared_models/shared_models.dart';

import '../domain/provider_policy.dart';

class WorkerApiException implements Exception {
  const WorkerApiException(this.statusCode, this.code, this.message);

  final int statusCode;
  final String code;
  final String message;

  @override
  String toString() => 'WorkerApiException($statusCode, $code): $message';
}

class WorkerApiClient {
  WorkerApiClient({ApiClient? api, Future<String?> Function()? tokenProvider})
      : _api = api ??
            ApiClient(
              // ApiConstants.baseUrl is backed by --dart-define=API_BASE_URL.
              baseUrl: ApiConstants.baseUrl,
              tokenProvider: tokenProvider ?? _firebaseToken,
            );

  factory WorkerApiClient.withApi(ApiClient api) => WorkerApiClient(api: api);

  final ApiClient _api;

  static Future<String?> _firebaseToken() async => FirebaseAuth.instance.currentUser?.getIdToken();

  Future<ProviderProfile> getProviderMe() async {
    final response = await _get('/api/provider/me');
    return ProviderProfile.fromJson(_unwrapMap(response));
  }

  Future<List<ServiceListing>> getProviderListings() async {
    final raw = await _get('/api/provider/listings');
    return _unwrapList(raw).map(ServiceListing.fromJson).toList();
  }

  Future<ServiceListing> createListing(ListingDraft draft) async {
    final raw = await _send(
      () => _api.post<dynamic>('/api/provider/listings', data: draft.toPayload()),
    );
    return ServiceListing.fromJson(_unwrapMap(raw));
  }

  Future<ServiceListing> updateListing(ListingDraft draft) async {
    final id = draft.id;
    if (id == null || id.isEmpty) {
      throw const WorkerApiException(0, 'INVALID_LISTING', 'A listing id is required to update.');
    }
    final raw = await _send(
      () => _api.patch<dynamic>(
        '/api/provider/listings',
        data: <String, dynamic>{'id': id, ...draft.toPayload()},
      ),
    );
    return ServiceListing.fromJson(_unwrapMap(raw));
  }

  Future<void> deleteListing(String id) async {
    if (id.isEmpty) {
      throw const WorkerApiException(0, 'INVALID_LISTING', 'A listing id is required to delete.');
    }
    await _send(() => _api.dio.delete<dynamic>(
          '/api/provider/listings',
          queryParameters: <String, dynamic>{'id': id},
        ));
  }

  /// Updates only fields already accepted by the existing `/api/me` route.
  /// Role, status, university scope on provider docs and approvals are not
  /// provider-editable.
  Future<void> patchMyProfile(Map<String, dynamic> patch) async {
    const allowed = <String>{'displayName', 'phone', 'photoUrl', 'address', 'emergencyContact'};
    final payload = <String, dynamic>{
      for (final entry in patch.entries)
        if (allowed.contains(entry.key)) entry.key: entry.value,
    };
    if (payload.isEmpty) {
      throw const WorkerApiException(0, 'INVALID_PROFILE', 'No editable profile fields supplied.');
    }
    await _send(() => _api.patch<dynamic>('/api/me', data: payload));
  }

  /// Onboarding uses the validated `/api/me` university patch. The Worker
  /// checks that the university exists and is active before writing.
  Future<void> setMyUniversity(String universityId) async {
    if (universityId.trim().isEmpty) {
      throw const WorkerApiException(0, 'INVALID_UNIVERSITY', 'Select a university.');
    }
    await _send(() => _api.patch<dynamic>('/api/me', data: <String, dynamic>{'universityId': universityId.trim()}));
  }

  /// Requests a presigned PUT for `products/{uid}/{uuid}.{ext}`, uploads the
  /// bytes without leaking the Firebase token to R2, and returns the public URL
  /// supplied by the Worker.
  Future<String> uploadListingImage({
    required String uid,
    required Uint8List bytes,
    required String mimeType,
  }) async {
    if (uid.isEmpty) {
      throw const WorkerApiException(0, 'UNAUTHORIZED', 'Sign in again before uploading an image.');
    }
    final extension = _imageExtension(mimeType);
    final key = 'products/$uid/${_uuid()}.$extension';
    final raw = await _send(
      () => _api.post<dynamic>(
        '/api/storage/upload-auth',
        data: <String, dynamic>{
          'bucket': 'public',
          'key': key,
          'contentType': mimeType,
          'sizeBytes': bytes.length,
        },
      ),
    );
    final data = _unwrapMap(raw);
    final uploadUrl = _text(data['uploadUrl']) ?? _text(data['url']);
    if (uploadUrl == null) {
      throw const WorkerApiException(0, 'UPLOAD_FAILED', 'Worker did not return an upload URL.');
    }
    try {
      await _api.dio.put<void>(
        uploadUrl,
        data: bytes,
        options: Options(
          headers: <String, dynamic>{'Content-Type': mimeType},
          extra: <String, dynamic>{'skipAuth': true},
        ),
      );
    } on DioException catch (error) {
      throw WorkerApiException(
        error.response?.statusCode ?? 0,
        'UPLOAD_FAILED',
        'Image upload failed: ${error.message}',
      );
    }

    final publicUrl = _text(data['publicUrl']) ?? _text(data['imageUrl']) ?? _text(data['objectUrl']);
    if (publicUrl == null) {
      throw const WorkerApiException(
        0,
        'UPLOAD_FAILED',
        'Worker did not return a public image URL for the uploaded file.',
      );
    }
    return publicUrl;
  }

  Future<dynamic> _get(String path) async => _send(() => _api.get<dynamic>(path));

  Future<dynamic> _send(Future<Response<dynamic>> Function() call) async {
    try {
      final response = await call();
      final status = response.statusCode ?? 0;
      if (status < 200 || status >= 300) {
        throw WorkerApiException(status, 'REQUEST_FAILED', 'Request failed ($status)');
      }
      return response.data;
    } on DioException catch (error) {
      final status = error.response?.statusCode ?? 0;
      final body = error.response?.data;
      var code = status == 401 || status == 403 ? 'UNAUTHORIZED' : 'REQUEST_FAILED';
      var message = status == 401 ? 'Please sign in again.' : 'Could not reach the server.';
      if (body is Map) {
        final detail = body['error'];
        if (detail is Map) {
          code = (detail['code'] as String?) ?? code;
          message = (detail['message'] as String?) ?? message;
        } else if (body['message'] is String) {
          message = body['message'] as String;
        }
      }
      throw WorkerApiException(status, code, message);
    }
  }

  static String? _text(dynamic value) {
    if (value is! String) return null;
    final trimmed = value.trim();
    return trimmed.isEmpty ? null : trimmed;
  }

  static Map<String, dynamic> _unwrapMap(dynamic data) {
    if (data is Map<String, dynamic>) {
      final inner = data['data'];
      if (inner is Map<String, dynamic>) return inner;
      if (inner is Map) return Map<String, dynamic>.from(inner);
      return data;
    }
    if (data is Map) return Map<String, dynamic>.from(data);
    throw const WorkerApiException(0, 'INVALID_RESPONSE', 'Unexpected Worker response.');
  }

  static List<Map<String, dynamic>> _unwrapList(dynamic data) {
    Object? value = data;
    if (data is Map) {
      value = data['data'];
      if (value is Map) value = value['items'] ?? value['listings'] ?? value['data'];
    }
    if (value is! List) {
      throw const WorkerApiException(0, 'INVALID_RESPONSE', 'Unexpected list response from Worker.');
    }
    return value
        .whereType<Map>()
        .map((e) => Map<String, dynamic>.from(e))
        .toList();
  }

  static String _imageExtension(String mimeType) {
    switch (mimeType.toLowerCase()) {
      case 'image/png':
        return 'png';
      case 'image/webp':
        return 'webp';
      case 'image/heic':
        return 'heic';
      default:
        return 'jpg';
    }
  }

  static String _uuid() {
    final random = Random.secure();
    String hex(int length) => List<int>.generate(length, (_) => random.nextInt(256))
        .map((byte) => byte.toRadixString(16).padLeft(2, '0'))
        .join();
    return '${hex(4)}-${hex(2)}-4${hex(1)}-${(8 + random.nextInt(4)).toRadixString(16)}${hex(1)}-${hex(6)}';
  }
}
