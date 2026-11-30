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

  // --- Provider orders ---------------------------------------------------

  /// Unified orders across approved services. University scope and provider
  /// ownership are enforced by the Worker.
  Future<List<Map<String, dynamic>>> getProviderOrders({
    String? serviceKey,
    String? status,
    int limit = 100,
  }) async {
    final queryParameters = <String, dynamic>{
      if (serviceKey != null && serviceKey.isNotEmpty) 'serviceKey': serviceKey,
      if (status != null && status.isNotEmpty) 'status': status,
      'limit': limit,
    };
    final raw = await _send(
      () => _api.get<dynamic>(
        '/api/provider/orders',
        queryParameters: queryParameters,
      ),
    );
    return _unwrapOrders(raw);
  }

  Future<Map<String, dynamic>> updateOrderStatus(
    String collection,
    String id,
    String status,
  ) async {
    if (collection.isEmpty || id.isEmpty) {
      throw const WorkerApiException(0, 'INVALID_ORDER', 'Order collection and id are required.');
    }
    final path = '/api/provider/orders/${Uri.encodeComponent(collection)}/${Uri.encodeComponent(id)}/status';
    final raw = await _send(() => _api.patch<dynamic>(path, data: <String, dynamic>{'status': status}));
    return _unwrapMap(raw);
  }

  Future<void> archiveOrder(String collection, String id) async {
    if (collection.isEmpty || id.isEmpty) {
      throw const WorkerApiException(0, 'INVALID_ORDER', 'Order collection and id are required.');
    }
    final path = '/api/provider/orders/${Uri.encodeComponent(collection)}/${Uri.encodeComponent(id)}/archive';
    await _send(() => _api.post<dynamic>(path));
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
    void Function(int sent, int total)? onSendProgress,
  }) async {
    if (uid.isEmpty) {
      throw const WorkerApiException(0, 'UNAUTHORIZED', 'Sign in again before uploading an image.');
    }
    final extension = _imageExtension(mimeType);
    final key = productUploadKey(uid, extension);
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
        // `skipAuth` strips the Firebase token; the signed Content-Type must
        // match the MIME type sent to upload-auth.
        options: Options(
          contentType: mimeType,
          headers: <String, dynamic>{'Content-Type': mimeType},
          extra: <String, dynamic>{'skipAuth': true},
        ),
        onSendProgress: onSendProgress,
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
      final parsed = _errorFromBody(error.response?.data, status);
      throw WorkerApiException(status, parsed.$1, parsed.$2);
    }
  }

  /// Turns Worker error envelopes into actionable, user-visible text. Never
  /// collapse validation/403/500 responses into a generic "no-op" failure.
  static (String, String) _errorFromBody(dynamic body, int status) {
    var code = status == 401 || status == 403 ? 'UNAUTHORIZED' : 'REQUEST_FAILED';
    var message = status == 401
        ? 'Please sign in again.'
        : status == 403
            ? 'You do not have permission to do that.'
            : status >= 500
                ? 'The server could not complete the request. Please try again.'
                : status == 400
                    ? 'The server rejected the request.'
                    : 'Could not reach the server.';
    if (body is Map) {
      final detail = body['error'];
      if (detail is Map) {
        code = (detail['code'] as String?) ?? code;
        message = (detail['message'] as String?) ?? message;
        final details = detail['details'];
        if (message.contains('Invalid listing') && details is Map) {
          final fields = details['fieldErrors'];
          if (fields is Map && fields.isNotEmpty) {
            message = 'Invalid listing: ${fields.keys.join(', ')}';
          }
        }
      } else if (detail is String && detail.isNotEmpty) {
        message = detail;
      } else if (body['message'] is String) {
        message = body['message'] as String;
      }
    }
    return (code, message);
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

  static List<Map<String, dynamic>> _unwrapOrders(dynamic data) {
    Object? value = data;
    if (data is Map) {
      value = data['data'];
      if (value is Map) value = value['orders'] ?? value['items'];
    }
    if (value is! List) return const <Map<String, dynamic>>[];
    return value
        .whereType<Map>()
        .map((e) => Map<String, dynamic>.from(e))
        .toList();
  }

  static String _imageExtension(String mimeType) {
    switch (mimeType.toLowerCase().split(';').first.trim()) {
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

}

final RegExp _productUploadUuidPattern = RegExp(
  r'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$',
);

/// Secure UUID v4 using `Random.secure()`, with no extra dependency.
String newProductUploadUuid() {
  final random = Random.secure();
  final bytes = List<int>.generate(16, (_) => random.nextInt(256));
  // RFC 4122 version 4 UUID: set the version and variant bits explicitly.
  bytes[6] = (bytes[6] & 0x0f) | 0x40;
  bytes[8] = (bytes[8] & 0x3f) | 0x80;
  final hex = bytes.map((byte) => byte.toRadixString(16).padLeft(2, '0')).join();
  return '${hex.substring(0, 8)}-${hex.substring(8, 12)}-${hex.substring(12, 16)}-${hex.substring(16, 20)}-${hex.substring(20)}';
}

bool isProductUploadUuidV4(String value) =>
    _productUploadUuidPattern.hasMatch(value.toLowerCase());

/// Worker-validated product key: `products/{uid}/{uuid}.{ext}`.
String productUploadKey(String uid, String extension, {String? nonce}) {
  final safeUid = uid.trim().replaceAll(RegExp(r'[^A-Za-z0-9_-]'), '');
  if (safeUid.isEmpty) {
    throw const WorkerApiException(0, 'UNAUTHORIZED', 'Sign in again before uploading an image.');
  }
  if (nonce != null && !_productUploadUuidPattern.hasMatch(nonce.toLowerCase())) {
    throw ArgumentError.value(nonce, 'nonce', 'Expected a UUID v4 upload id');
  }
  final id = nonce?.toLowerCase() ?? newProductUploadUuid();
  return 'products/$safeUid/$id.${extension.toLowerCase()}';
}

/// ImagePicker may report no MIME type on web, and compression is not used here,
/// so detect the actual bytes before signing the presigned PUT Content-Type.
String detectImageMimeType(List<int> bytes, {String fallback = 'image/jpeg'}) {
  if (bytes.length >= 3 && bytes[0] == 0xFF && bytes[1] == 0xD8 && bytes[2] == 0xFF) {
    return 'image/jpeg';
  }
  if (bytes.length >= 8 &&
      bytes[0] == 0x89 &&
      bytes[1] == 0x50 &&
      bytes[2] == 0x4E &&
      bytes[3] == 0x47 &&
      bytes[4] == 0x0D &&
      bytes[5] == 0x0A &&
      bytes[6] == 0x1A &&
      bytes[7] == 0x0A) {
    return 'image/png';
  }
  if (bytes.length >= 12 &&
      bytes[0] == 0x52 &&
      bytes[1] == 0x49 &&
      bytes[2] == 0x46 &&
      bytes[3] == 0x46 &&
      bytes[8] == 0x57 &&
      bytes[9] == 0x45 &&
      bytes[10] == 0x42 &&
      bytes[11] == 0x50) {
    return 'image/webp';
  }
  return fallback;
}
