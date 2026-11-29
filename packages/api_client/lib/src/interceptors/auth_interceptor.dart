// lib/src/interceptors/auth_interceptor.dart
import 'package:dio/dio.dart';

/// Attaches the current Firebase ID token to API requests.
/// Set `extra: {'skipAuth': true}` on requests to third-party presigned URLs
/// (e.g. Cloudflare R2) so no Firebase token leaks to external hosts.
class AuthInterceptor extends Interceptor {
  final Future<String?> Function() tokenProvider;
  AuthInterceptor(this.tokenProvider);

  @override
  void onRequest(RequestOptions options, RequestInterceptorHandler handler) async {
    if (options.extra['skipAuth'] != true) {
      final token = await tokenProvider();
      if (token != null) options.headers['Authorization'] = 'Bearer $token';
    } else {
      options.headers.remove('Authorization');
    }
    handler.next(options);
  }
}
