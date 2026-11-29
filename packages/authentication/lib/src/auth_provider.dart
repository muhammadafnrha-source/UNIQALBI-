// lib/src/auth_provider.dart
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'auth_service.dart';

final authServiceProvider = Provider<AuthService>((ref) => AuthService());

final authStateProvider = StreamProvider((ref) {
  return ref.read(authServiceProvider).authStateChanges();
});
