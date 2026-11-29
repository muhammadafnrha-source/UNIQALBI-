// lib/src/api_client.dart
import 'package:dio/dio.dart';
import 'package:uniqalbi_core/core.dart';
import 'interceptors/auth_interceptor.dart';
import 'interceptors/retry_interceptor.dart';

class ApiClient {
  final Dio dio;
  ApiClient({required String baseUrl, required Future<String?> Function() tokenProvider})
      : dio = Dio(BaseOptions(baseUrl: baseUrl, connectTimeout: const Duration(seconds: 15), receiveTimeout: const Duration(seconds: 30))) {
    dio.interceptors.add(AuthInterceptor(tokenProvider));
    dio.interceptors.add(RetryInterceptor());
  }

  Future<Response<T>> get<T>(String path, {Map<String, dynamic>? queryParameters}) =>
      dio.get<T>(path, queryParameters: queryParameters);

  Future<Response<T>> post<T>(String path, {dynamic data, Map<String, dynamic>? queryParameters}) =>
      dio.post<T>(path, data: data, queryParameters: queryParameters);

  Future<Response<T>> patch<T>(String path, {dynamic data}) => dio.patch<T>(path, data: data);

  Future<Response<T>> delete<T>(String path) => dio.delete<T>(path);
}
