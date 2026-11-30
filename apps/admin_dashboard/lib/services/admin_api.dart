// Authenticated API client for admin-only Worker endpoints.
//
// All privileged mutations go through the Cloudflare Worker. This file only
// accepts raw authenticated reads (Firestore snapshots) in the pages; no
// client-side privileged Firestore writes are performed anywhere in the admin
// dashboard.
import 'dart:math';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uniqalbi_api_client/api_client.dart';
import 'package:uniqalbi_core/core.dart';

final adminApiProvider = Provider<AdminApi>((ref) {
  return AdminApi(
    ApiClient(
      baseUrl: ApiConstants.baseUrl,
      tokenProvider: () async => FirebaseAuth.instance.currentUser?.getIdToken(),
    ),
  );
});

/// Thin wrapper that keeps the generic HTTP calls used by the older pages and
/// adds typed methods for the Worker admin contracts.
class AdminApi {
  AdminApi(this._client);

  final ApiClient _client;

  Dio get dio => _client.dio;

  Future<Response<T>> get<T>(String path, {Map<String, dynamic>? queryParameters}) =>
      _client.get<T>(path, queryParameters: queryParameters);

  Future<Response<T>> post<T>(String path, {dynamic data, Map<String, dynamic>? queryParameters}) =>
      _client.post<T>(path, data: data, queryParameters: queryParameters);

  Future<Response<T>> patch<T>(String path, {dynamic data}) =>
      _client.patch<T>(path, data: data);

  Future<Response<T>> delete<T>(String path) => _client.delete<T>(path);

  Map<String, dynamic> _query({
    String? universityId,
    String? status,
    String? approvalStatus,
    String? serviceKey,
    String? search,
  }) =>
      <String, dynamic>{
        if (universityId != null && universityId.isNotEmpty) 'universityId': universityId,
        if (status != null && status.isNotEmpty) 'status': status,
        if (approvalStatus != null && approvalStatus.isNotEmpty) 'approvalStatus': approvalStatus,
        if (serviceKey != null && serviceKey.isNotEmpty) 'serviceKey': serviceKey,
        if (search != null && search.isNotEmpty) 'search': search,
      };

  // --- Banners -----------------------------------------------------------

  Future<List<Map<String, dynamic>>> listBanners({String? universityId, String? status}) async =>
      parseAdminDocs((await get('/admin/banners', queryParameters: _query(universityId: universityId, status: status))).data);

  Future<Map<String, dynamic>> createBanner(Map<String, dynamic> data) async =>
      unwrapData((await post('/admin/banners', data: data)).data);

  Future<Map<String, dynamic>> updateBanner(String id, Map<String, dynamic> data) async =>
      unwrapData((await patch('/admin/banners/${Uri.encodeComponent(id)}', data: data)).data);

  Future<void> deleteBanner(String id) =>
      delete('/admin/banners/${Uri.encodeComponent(id)}');

  // --- Announcements -----------------------------------------------------

  Future<List<Map<String, dynamic>>> listAnnouncements({
    String? universityId,
    String? status,
  }) async =>
      parseAdminDocs((await get('/admin/announcements',
              queryParameters: _query(universityId: universityId, status: status)))
          .data);

  Future<Map<String, dynamic>> createAnnouncement(Map<String, dynamic> data) async =>
      unwrapData((await post('/admin/announcements', data: data)).data);

  Future<Map<String, dynamic>> updateAnnouncement(String id, Map<String, dynamic> data) async =>
      unwrapData((await patch('/admin/announcements/${Uri.encodeComponent(id)}', data: data)).data);

  Future<void> deleteAnnouncement(String id) =>
      delete('/admin/announcements/${Uri.encodeComponent(id)}');

  // --- Providers ---------------------------------------------------------

  Future<List<Map<String, dynamic>>> listProviders({String? universityId, String? status}) async =>
      parseAdminDocs((await get('/admin/providers',
              queryParameters: _query(universityId: universityId, status: status)))
          .data);

  /// Sends the temporary password exactly once. Callers must discard it after
  /// showing the one-time credential; it is never persisted in app state.
  Future<Map<String, dynamic>> createProvider({
    required String email,
    required String displayName,
    String? phone,
    required String universityId,
    required List<String> serviceCategoryKeys,
    required String temporaryPassword,
  }) async =>
      unwrapData((await post('/admin/providers', data: <String, dynamic>{
        'email': email.trim(),
        'displayName': displayName.trim(),
        if (phone != null && phone.trim().isNotEmpty) 'phone': phone.trim(),
        'universityId': universityId,
        'serviceCategoryKeys': serviceCategoryKeys,
        'temporaryPassword': temporaryPassword,
      })).data);

  Future<Map<String, dynamic>> updateProvider(String uid, Map<String, dynamic> data) async =>
      unwrapData((await patch('/admin/providers/${Uri.encodeComponent(uid)}', data: data)).data);

  /// The Worker generates and returns a one-time password; the client never
  /// supplies a new password value.
  Future<Map<String, dynamic>> resetProviderPassword(String uid) async =>
      unwrapData((await post('/admin/providers/${Uri.encodeComponent(uid)}/reset-password')).data);

  Future<void> deleteProvider(String uid) =>
      delete('/admin/providers/${Uri.encodeComponent(uid)}');

  // --- Orders admins -----------------------------------------------------

  /// The Worker mints the password when [temporaryPassword] is omitted, and
  /// always returns it exactly once in the response for display to the admin.
  Future<Map<String, dynamic>> createOrdersAdmin({
    required String email,
    required String displayName,
    required String universityId,
    String? phone,
    String? temporaryPassword,
  }) async =>
      unwrapData((await post('/admin/orders-admins', data: <String, dynamic>{
        'email': email.trim(),
        'displayName': displayName.trim(),
        'universityId': universityId,
        if (phone != null && phone.trim().isNotEmpty) 'phone': phone.trim(),
        if (temporaryPassword != null && temporaryPassword.isNotEmpty)
          'temporaryPassword': temporaryPassword,
      })).data);

  Future<List<Map<String, dynamic>>> listOrdersAdmins({
    String? universityId,
    String? status,
  }) async =>
      parseAdminDocs((await get('/admin/orders-admins',
              queryParameters: _query(universityId: universityId, status: status)))
          .data);

  Future<Map<String, dynamic>> setOrdersAdminStatus(String uid, String status) async =>
      unwrapData((await patch(
        '/admin/orders-admins/${Uri.encodeComponent(uid)}',
        data: <String, dynamic>{'status': status},
      )).data);

  /// The Worker generates and returns a new one-time password.
  Future<Map<String, dynamic>> resetOrdersAdminPassword(String uid) async =>
      unwrapData((await post(
        '/admin/orders-admins/${Uri.encodeComponent(uid)}/reset-password',
      )).data);

  // --- Unified orders ----------------------------------------------------

  Future<List<Map<String, dynamic>>> getOrders({
    String? serviceKey,
    String? universityId,
    String? status,
    String? categoryId,
    int limit = 100,
  }) async {
    final queryParameters = <String, dynamic>{
      if (serviceKey != null && serviceKey.isNotEmpty) 'serviceKey': serviceKey,
      if (universityId != null && universityId.isNotEmpty) 'universityId': universityId,
      if (status != null && status.isNotEmpty) 'status': status,
      if (categoryId != null && categoryId.isNotEmpty) 'categoryId': categoryId,
      'limit': limit,
    };
    return parseAdminDocs((await get('/admin/orders', queryParameters: queryParameters)).data);
  }

  Future<Map<String, dynamic>> updateOrderStatus(
    String collection,
    String id,
    String status,
  ) async =>
      unwrapData((await patch(
        '/admin/orders/${Uri.encodeComponent(collection)}/${Uri.encodeComponent(id)}/status',
        data: <String, dynamic>{'status': status},
      )).data);

  Future<void> archiveOrder(String collection, String id) => post(
        '/admin/orders/${Uri.encodeComponent(collection)}/${Uri.encodeComponent(id)}/archive',
      );

  // --- Unified listings --------------------------------------------------

  Future<List<Map<String, dynamic>>> listListings({
    String? universityId,
    String? approvalStatus,
    String? serviceKey,
    String? search,
  }) async =>
      parseAdminDocs((await get('/admin/listings',
              queryParameters: _query(
                universityId: universityId,
                approvalStatus: approvalStatus,
                serviceKey: serviceKey,
                search: search,
              )))
          .data);

  Future<Map<String, dynamic>> updateListing(String id, Map<String, dynamic> data) async =>
      unwrapData((await patch('/admin/listings/${Uri.encodeComponent(id)}', data: data)).data);

  Future<Map<String, dynamic>> setListingApproval(String id, String approvalStatus) =>
      updateListing(id, <String, dynamic>{'approvalStatus': approvalStatus});

  Future<void> removeListing(String id) =>
      delete('/admin/listings/${Uri.encodeComponent(id)}');

  // --- Roles and permissions --------------------------------------------

  Future<List<Map<String, dynamic>>> listRoles() async =>
      parseAdminDocs((await get('/admin/roles')).data);

  Future<Map<String, dynamic>> updateRole({
    required String userId,
    String? role,
    Map<String, dynamic>? permissions,
  }) async =>
      unwrapData((await patch('/admin/roles', data: <String, dynamic>{
        'userId': userId,
        if (role != null) 'role': role,
        if (permissions != null) 'permissions': permissions,
      })).data);

  // --- Moderation --------------------------------------------------------

  /// [queue] is one of `reports`, `posts`, `comments` or `uniqsnap`.
  Future<List<Map<String, dynamic>>> moderationQueue(
    String queue, {
    String? status,
    String? universityId,
  }) async =>
      parseAdminDocs((await get('/admin/moderation/${Uri.encodeComponent(queue)}',
              queryParameters: _query(universityId: universityId, status: status)))
          .data);

  Future<Map<String, dynamic>> resolveModeration(
    String queue,
    String id,
    Map<String, dynamic> data,
  ) async =>
      unwrapData((await patch(
        '/admin/moderation/${Uri.encodeComponent(queue)}/${Uri.encodeComponent(id)}',
        data: data,
      )).data);

  /// Existing audited Worker endpoint used when acting on a reported post.
  Future<void> removeCommunityPost(String id) =>
      post('/admin/community/posts/${Uri.encodeComponent(id)}/remove');

  /// [action] is one of `hide`, `remove` or `restrict`.
  Future<Map<String, dynamic>> moderateUniqSnap(String id, String action) async =>
      unwrapData((await post(
        '/admin/uniqsnap/${Uri.encodeComponent(id)}/${Uri.encodeComponent(action)}',
      )).data);

  // --- Configuration -----------------------------------------------------

  static const defaultConfigKeys = <String>[
    'app',
    'login',
    'dashboard',
    'university',
    'system',
    'features',
  ];

  /// The Worker may expose a dynamic key list. Older deployments return 404,
  /// in which case the three canonical sections are used.
  Future<List<String>> listConfigKeys() async {
    try {
      final response = await get('/admin/config');
      final payload = response.data;
      if (payload is List) {
        return payload.map((e) => '$e').where((e) => e.isNotEmpty).toList();
      }
      if (payload is Map) {
        final data = payload['data'];
        if (data is List) {
          final keys = <String>[];
          for (final entry in data) {
            if (entry is String) {
              keys.add(entry);
            } else if (entry is Map) {
              final key = entry['key'] ?? entry['id'];
              if (key != null) keys.add('$key');
            }
          }
          if (keys.isNotEmpty) return keys;
        }
      }
    } on DioException catch (e) {
      if (e.response?.statusCode != 404) rethrow;
    }
    return List<String>.from(defaultConfigKeys);
  }

  Future<Map<String, dynamic>> getConfig(String key, {String? universityId}) async {
    final response = await get('/admin/config/${Uri.encodeComponent(key)}',
        queryParameters: universityId == null || universityId.isEmpty
            ? null
            : <String, dynamic>{'universityId': universityId});
    return parseConfigValues(response.data);
  }

  /// Sends plain values; the Worker validates/types them and owns the audit
  /// entry. `values` is the body shape expected by `/admin/config/{key}`.
  Future<Map<String, dynamic>> saveConfig(
    String key,
    Map<String, dynamic> values, {
    String? universityId,
  }) async =>
      unwrapData((await dio.put<Map<String, dynamic>>(
        '/admin/config/${Uri.encodeComponent(key)}',
        data: <String, dynamic>{
          'values': values,
          if (universityId != null && universityId.isNotEmpty) 'universityId': universityId,
        },
      )).data ?? const <String, dynamic>{});

  // --- Storage uploads ---------------------------------------------------

  /// Requests a strictly-prefixed signed PUT URL from `/api/storage/upload-auth`.
  Future<UploadTicket> requestBannerUpload({
    required String uid,
    required String contentType,
    required int sizeBytes,
    String? nonce,
  }) async {
    final extension = extensionForContentType(contentType);
    if (extension == null) {
      throw ArgumentError.value(contentType, 'contentType', 'Unsupported image type');
    }
    final key = bannerUploadKey(uid, extension, nonce: nonce);
    // The bucket is derived by the Worker from the validated key prefix.
    final response = await post('/api/storage/upload-auth', data: <String, dynamic>{
      'key': key,
      'contentType': contentType,
      'sizeBytes': sizeBytes,
    });
    final data = unwrapData(response.data);
    return UploadTicket.fromJson(data, fallbackKey: key);
  }

  /// Uploads bytes to the signed R2 URL returned by the Worker.
  Future<void> uploadBytes({
    required String uploadUrl,
    required Uint8List bytes,
    required String contentType,
    void Function(int sent, int total)? onSendProgress,
  }) =>
      dio.put<void>(
        uploadUrl,
        data: bytes,
        // A presigned R2 URL must never receive the admin Firebase token.
        options: Options(contentType: contentType, extra: const <String, dynamic>{'skipAuth': true}),
        onSendProgress: onSendProgress,
      );

  /// Removes a previously uploaded public banner asset. Best-effort: callers
  /// should clear the document reference through the Worker first.
  Future<void> removePublicAsset(String? key) async {
    if (key == null || key.isEmpty) return;
    final encoded = key.split('/').map(Uri.encodeComponent).join('/');
    await delete('/api/storage/public/$encoded');
  }
}

class UploadTicket {
  final String uploadUrl;
  final String key;
  final String bucket;
  final String publicUrl;
  final int expiresIn;

  const UploadTicket({
    required this.uploadUrl,
    required this.key,
    required this.bucket,
    required this.publicUrl,
    this.expiresIn = 300,
  });

  factory UploadTicket.fromJson(Map<String, dynamic> json, {required String fallbackKey}) {
    final uploadUrl = '${json['uploadUrl'] ?? ''}';
    final rawPublic = json['publicUrl'] ?? json['url'];
    if (rawPublic == null || '$rawPublic'.isEmpty) {
      throw StateError(
        'upload-auth did not return a public image URL; cannot store a banner',
      );
    }
    return UploadTicket(
      uploadUrl: uploadUrl,
      key: '${json['key'] ?? fallbackKey}',
      bucket: '${json['bucket'] ?? 'public'}',
      publicUrl: '$rawPublic'.split('?').first,
      expiresIn: (json['expiresIn'] as num?)?.toInt() ?? 300,
    );
  }
}

final RegExp _uploadUuidPattern = RegExp(
  r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$',
);

String _newUploadUuid() {
  final random = Random.secure();
  String hex(int count) =>
      List.generate(count, (_) => random.nextInt(16).toRadixString(16)).join();
  return '${hex(8)}-${hex(4)}-4${hex(3)}-'
      '${(random.nextInt(4) + 8).toRadixString(16)}${hex(3)}-${hex(12)}';
}

/// Builds the server-validated banner prefix: `banners/{uid}/{uuid}.{ext}`.
String bannerUploadKey(String uid, String extension, {String? nonce}) {
  final safeUid = uid.trim().replaceAll(RegExp(r'[^a-zA-Z0-9_-]'), '');
  if (nonce != null && !_uploadUuidPattern.hasMatch(nonce)) {
    throw ArgumentError.value(nonce, 'nonce', 'Expected a UUID-formatted upload id');
  }
  final id = nonce?.toLowerCase() ?? _newUploadUuid();
  return 'banners/${safeUid.isEmpty ? 'anonymous' : safeUid}/$id.$extension';
}

bool isBannerUploadKeyValid(String key, String uid) {
  final parts = key.split('/');
  if (parts.length != 3 || parts.first != 'banners' || parts[1] != uid) return false;
  final file = parts.last;
  final dot = file.lastIndexOf('.');
  if (dot <= 0) return false;
  final id = file.substring(0, dot);
  final extension = file.substring(dot + 1).toLowerCase();
  return _uploadUuidPattern.hasMatch(id) &&
      const <String>{'jpg', 'jpeg', 'png', 'webp'}.contains(extension);
}

String? extensionForContentType(String contentType) {
  switch (contentType.toLowerCase().split(';').first.trim()) {
    case 'image/jpeg':
      return 'jpg';
    case 'image/png':
      return 'png';
    case 'image/webp':
      return 'webp';
    default:
      return null;
  }
}

/// Extracts a banner storage key from a public URL when possible.
String? bannerKeyFromUrl(String value) {
  final uri = Uri.tryParse(value);
  if (uri == null) return null;
  final segments = uri.pathSegments;
  final index = segments.indexOf('banners');
  if (index < 0 || index + 2 >= segments.length) return null;
  return segments.skip(index).join('/');
}

Map<String, dynamic> unwrapData(dynamic body) {
  if (body is Map && body['data'] is Map) return (body['data'] as Map).cast<String, dynamic>();
  if (body is Map) return body.cast<String, dynamic>();
  return <String, dynamic>{};
}

/// Normalizes both the Worker's flat response and raw Firestore documents.
List<Map<String, dynamic>> parseAdminDocs(dynamic body) {
  final payload = body is List ? body : (body is Map ? body['data'] : null);
  if (payload is! List) return const <Map<String, dynamic>>[];
  return payload.whereType<Map>().map(normalizeAdminDoc).toList();
}

Map<String, dynamic> normalizeAdminDoc(Map raw) {
  final rawFields = raw['fields'];
  final source = rawFields is Map ? rawFields : raw;
  final out = <String, dynamic>{};
  source.forEach((key, value) {
    out['$key'] = plainFirestoreValue(value);
  });
  final id = raw['id'] ?? (raw['name'] is String ? (raw['name'] as String).split('/').last : null);
  if (id != null) out['id'] = '$id';
  return out;
}

dynamic plainFirestoreValue(dynamic value) {
  if (value is! Map) return value;
  if (value.containsKey('stringValue')) return value['stringValue'];
  if (value.containsKey('integerValue')) return int.tryParse('${value['integerValue']}') ?? 0;
  if (value.containsKey('doubleValue')) return num.tryParse('${value['doubleValue']}') ?? 0.0;
  if (value.containsKey('booleanValue')) return value['booleanValue'] == true;
  if (value.containsKey('timestampValue')) return value['timestampValue'];
  if (value.containsKey('referenceValue')) return value['referenceValue'];
  if (value.containsKey('geoPointValue')) return value['geoPointValue'];
  if (value.containsKey('nullValue')) return null;
  if (value['arrayValue'] is Map) {
    final values = (value['arrayValue'] as Map)['values'];
    if (values is List) return values.map(plainFirestoreValue).toList();
    return const <dynamic>[];
  }
  if (value['mapValue'] is Map) {
    final fields = (value['mapValue'] as Map)['fields'];
    if (fields is Map) {
      return fields.map<String, dynamic>((k, v) => MapEntry('$k', plainFirestoreValue(v)));
    }
    return <String, dynamic>{};
  }
  return value;
}

Map<String, dynamic> parseConfigValues(dynamic body) {
  if (body is Map && body.containsKey('data') && body['data'] == null) {
    return <String, dynamic>{};
  }
  Map<String, dynamic> raw;
  if (body is Map && body['data'] is Map) {
    raw = (body['data'] as Map).cast<String, dynamic>();
  } else if (body is Map) {
    raw = body.cast<String, dynamic>();
  } else {
    return <String, dynamic>{};
  }

  final fields = raw['fields'];
  final source = fields is Map
      ? fields.map<String, dynamic>(
          (k, v) => MapEntry('$k', plainFirestoreValue(v)),
        )
      : Map<String, dynamic>.from(raw);

  // /admin/config/{key} stores editable settings under `values`; the outer
  // document metadata (key, version, audit fields) is not user-editable.
  final values = source['values'];
  if (values is Map) {
    return values.map<String, dynamic>(
      (k, v) => MapEntry('$k', plainFirestoreValue(v)),
    );
  }
  const metadataKeys = <String>{
    'name', 'id', 'key', 'version', 'status',
    'updatedAt', 'updatedBy', 'createdAt', 'createdBy',
  };
  return source..removeWhere((key, value) => metadataKeys.contains(key));
}

Map<String, dynamic> toFirestoreValue(dynamic value) {
  if (value == null) return <String, dynamic>{'nullValue': null};
  if (value is String) return <String, dynamic>{'stringValue': value};
  if (value is bool) return <String, dynamic>{'booleanValue': value};
  if (value is num) {
    return value == value.roundToDouble()
        ? <String, dynamic>{'integerValue': value.toInt().toString()}
        : <String, dynamic>{'doubleValue': value};
  }
  if (value is List) {
    return <String, dynamic>{
      'arrayValue': <String, dynamic>{
        'values': value.map(toFirestoreValue).toList(),
      },
    };
  }
  if (value is Map) {
    return <String, dynamic>{
      'mapValue': <String, dynamic>{
        'fields': value.map<String, dynamic>((k, v) => MapEntry('$k', toFirestoreValue(v))),
      },
    };
  }
  return <String, dynamic>{'stringValue': '$value'};
}

/// Extracts a readable message from a Dio/Firebase error.
String describeError(Object error) {
  if (error is DioException) {
    final data = error.response?.data;
    if (data is Map) {
      final e = data['error'];
      if (e is Map && e['message'] != null) return '${e['message']}';
    }
    return error.message ?? 'Request failed';
  }
  return '$error';
}
