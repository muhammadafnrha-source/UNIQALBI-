// lib/src/constants/api_constants.dart
/// API endpoints and environment configuration.
///
/// Override at build time with:
///   flutter build ... --dart-define=API_BASE_URL=https://api.example.com
///   flutter build ... --dart-define=APP_ENV=prod
class ApiConstants {
  static const String appEnv = String.fromEnvironment('APP_ENV', defaultValue: 'dev');
  static const String baseUrlDev = 'http://localhost:8787';
  static const String baseUrlProd = 'https://api.uniqalbi.com';

  static const String _override = String.fromEnvironment('API_BASE_URL');
  static String get baseUrl => _override.isNotEmpty ? _override : (appEnv == 'prod' ? baseUrlProd : baseUrlDev);
  static const String apiPrefix = '/api';
  static const String adminPrefix = '/admin';
  static bool get isProd => appEnv == 'prod';
}
