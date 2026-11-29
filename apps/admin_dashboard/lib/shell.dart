// apps/admin_dashboard/lib/shell.dart
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'services/admin_auth.dart';

class AdminShell extends ConsumerWidget {
  final Widget child;
  const AdminShell({super.key, required this.child});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final gate = ref.watch(adminAuthGateProvider);
    final session = gate.session;
    final loc = GoRouterState.of(context).matchedLocation;
    final items = navigationFor(session.role);

    Future<void> signOut() async {
      await gate.signOut();
      if (context.mounted) context.go('/login');
    }

    Widget sidebar({required double width}) => Container(
      width: width,
      color: Theme.of(context).brightness == Brightness.dark
          ? const Color(0xFF1C1C1E)
          : Colors.white,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SizedBox(height: 24),
          const Padding(
            padding: EdgeInsets.symmetric(horizontal: 20),
            child: Text(
              'UniQalbi Admin',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: Color(0xFFFF6B00)),
            ),
          ),
          if (session.role != null) ...[
            const SizedBox(height: 4),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: Text(
                _roleLabel(session.role!),
                style: TextStyle(fontSize: 12, color: Theme.of(context).colorScheme.outline),
              ),
            ),
          ],
          const SizedBox(height: 20),
          Expanded(
            child: ListView(
              padding: EdgeInsets.zero,
              children: items.map((item) {
                final selected = loc == item.path || loc.startsWith('${item.path}/');
                return ListTile(
                  selected: selected,
                  leading: Icon(item.icon, color: selected ? const Color(0xFFFF6B00) : null),
                  title: Text(item.label),
                  onTap: () {
                    Navigator.of(context).maybePop();
                    context.go(item.path);
                  },
                );
              }).toList(),
            ),
          ),
          const Divider(height: 1),
          ListTile(
            leading: const CircleAvatar(
              radius: 16,
              child: Icon(Icons.person, size: 18),
            ),
            title: Text(
              session.user?.email ?? 'Administrator',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 12),
            ),
            subtitle: const Text('Signed in', style: TextStyle(fontSize: 11)),
            trailing: IconButton(
              tooltip: 'Sign out',
              icon: const Icon(Icons.logout),
              onPressed: signOut,
            ),
          ),
          const SizedBox(height: 8),
        ],
      ),
    );

    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth < 900) {
          return Scaffold(
            appBar: AppBar(
              title: const Text('UniQalbi Admin'),
              actions: [
                IconButton(tooltip: 'Sign out', icon: const Icon(Icons.logout), onPressed: signOut),
              ],
            ),
            drawer: Drawer(child: sidebar(width: 280)),
            body: child,
          );
        }
        return Scaffold(
          body: Row(
            children: [
              sidebar(width: 240),
              const VerticalDivider(width: 1),
              Expanded(child: child),
            ],
          ),
        );
      },
    );
  }

  String _roleLabel(String role) => role
      .split('_')
      .map((part) => part.isEmpty ? part : part[0].toUpperCase() + part.substring(1))
      .join(' ');
}
