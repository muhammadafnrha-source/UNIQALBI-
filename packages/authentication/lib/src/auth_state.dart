// lib/src/auth_state.dart
import 'package:uniqalbi_shared_models/shared_models.dart';

class AuthState {
  final AppUser? user;
  final bool isLoading;
  final String? error;
  const AuthState({this.user, this.isLoading = false, this.error});
  AuthState copyWith({AppUser? user, bool? isLoading, String? error}) =>
      AuthState(user: user ?? this.user, isLoading: isLoading ?? this.isLoading, error: error);
}
