// apps/student_app/lib/features/auth/login_screen.dart
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:uniqalbi_design_system/design_system.dart';
import 'package:uniqalbi_authentication/authentication.dart';

class LoginScreen extends ConsumerStatefulWidget {
  const LoginScreen({super.key});
  @override
  ConsumerState<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends ConsumerState<LoginScreen> {
  final _email = TextEditingController();
  final _password = TextEditingController();
  bool _loading = false;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const SizedBox(height: 40),
              const Text('Welcome back', style: TextStyle(fontSize: 28, fontWeight: FontWeight.w700)),
              const Text('Sign in to UniQalbi', style: TextStyle(color: Colors.grey)),
              const SizedBox(height: 32),
              GlassCard(child: Column(children: [
                TextField(controller: _email, decoration: const InputDecoration(labelText: 'Email')),
                const SizedBox(height: 12),
                TextField(controller: _password, obscureText: true, decoration: const InputDecoration(labelText: 'Password')),
              ])),
              const SizedBox(height: 20),
              GlassButton(
                label: _loading ? 'Signing in...' : 'Sign In',
                onPressed: _loading ? null : _signIn,
                primary: true,
              ),
              const SizedBox(height: 12),
              OutlinedButton.icon(
                onPressed: _loading ? null : _googleSignIn,
                icon: const Icon(Icons.login),
                label: const Text('Continue with Google'),
              ),
              const Spacer(),
              TextButton(onPressed: () => context.go('/register'), child: const Text('Create account')),
              TextButton(onPressed: () => context.go('/universities'), child: const Text('Choose university first')),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _signIn() async {
    setState(() => _loading = true);
    try {
      await ref.read(authServiceProvider).signInEmail(_email.text.trim(), _password.text);
      // Let the splash resolve the live user document and university selection.
      if (mounted) context.go('/splash');
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e')));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _googleSignIn() async {
    try {
      await ref.read(authServiceProvider).signInGoogle();
      if (mounted) context.go('/splash');
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e')));
    }
  }
}
