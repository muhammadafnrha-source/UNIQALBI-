// lib/src/errors/app_exception.dart
class AppException implements Exception {
  final String code;
  final String message;
  final dynamic details;
  const AppException(this.code, this.message, {this.details});
  @override
  String toString() => 'AppException($code): $message';
}

class NetworkException extends AppException {
  const NetworkException(String message) : super('NETWORK_ERROR', message);
}
class UnauthorizedException extends AppException {
  const UnauthorizedException() : super('UNAUTHORIZED', 'Please sign in again.');
}
class NotFoundException extends AppException {
  const NotFoundException(String message) : super('NOT_FOUND', message);
}
