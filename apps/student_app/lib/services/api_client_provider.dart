// Shared, authenticated API client for all student-app services.
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uniqalbi_api_client/api_client.dart';
import 'package:uniqalbi_core/core.dart';

/// Returns a fresh Firebase ID token for every request. Tokens expire after
/// an hour, so reading `currentUser.getIdToken()` on demand avoids stale auth.
Future<String?> firebaseIdToken() async {
  try {
    return await FirebaseAuth.instance.currentUser?.getIdToken();
  } catch (_) {
    return null;
  }
}

final apiClientProvider = Provider<ApiClient>((ref) {
  return ApiClient(baseUrl: ApiConstants.baseUrl, tokenProvider: firebaseIdToken);
});
