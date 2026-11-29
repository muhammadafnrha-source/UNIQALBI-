// Authenticated API client for admin-only Worker endpoints.
import 'package:dio/dio.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uniqalbi_api_client/api_client.dart';
import 'package:uniqalbi_core/core.dart';

final adminApiProvider = Provider<ApiClient>((ref) {
  return ApiClient(
    baseUrl: ApiConstants.baseUrl,
    tokenProvider: () async => FirebaseAuth.instance.currentUser?.getIdToken(),
  );
});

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
