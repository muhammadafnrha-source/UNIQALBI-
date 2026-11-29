import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:uniqalbi_design_system/design_system.dart';
import '../services/admin_auth.dart';

class AdminUnauthorizedPage extends ConsumerWidget {
  const AdminUnauthorizedPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final session = ref.watch(adminAuthGateProvider).session;
    return Scaffold(
      body: Center(
        child: SizedBox(
          width: 420,
          child: GlassCard(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.lock_outline, size: 48, color: Color(0xFFFF6B00)),
                const SizedBox(height: 16),
                const Text('Admin access required', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700)),
                const SizedBox(height: 8),
                Text(
                  '${session.user?.email ?? 'This account'} does not have permission to use the Admin Dashboard.',
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 24),
                GlassButton(
                  label: 'Sign out',
                  onPressed: () async {
                    await ref.read(adminAuthGateProvider).signOut();
                    if (context.mounted) context.go('/login');
                  },
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
