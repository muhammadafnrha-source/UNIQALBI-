// Realtime in-app notification inbox with unread badge and Worker-backed read
// actions. Loading, error and empty states are all explicit.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:uniqalbi_design_system/design_system.dart';
import 'package:uniqalbi_shared_models/shared_models.dart';

import '../../services/notification_repository.dart';
import '../../services/realtime_providers.dart';

class NotificationsScreen extends ConsumerStatefulWidget {
  const NotificationsScreen({super.key});

  @override
  ConsumerState<NotificationsScreen> createState() => _NotificationsScreenState();
}

class _NotificationsScreenState extends ConsumerState<NotificationsScreen> {
  bool _busy = false;
  String? _actionError;

  @override
  Widget build(BuildContext context) {
    final own = ref.watch(ownNotificationsStreamProvider);
    final broadcasts = ref.watch(broadcastNotificationsProvider);
    final notifications = <AppNotification>[
      ...own.value ?? const <AppNotification>[],
      ...broadcasts.value ?? const <AppNotification>[],
    ]..sort((a, b) {
        final left = a.createdAt ?? DateTime.fromMillisecondsSinceEpoch(0);
        final right = b.createdAt ?? DateTime.fromMillisecondsSinceEpoch(0);
        return right.compareTo(left);
      });
    final unread = notifications.where((n) => !n.read).toList();

    return Scaffold(
      appBar: GlassAppBar(
        title: 'Notifications',
        actions: [
          if (unread.isNotEmpty)
            TextButton(
              onPressed: _busy ? null : () => _markAll(context, unread),
              child: const Text('Mark all read'),
            ),
        ],
      ),
      body: Column(
        children: [
          if (_actionError != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
              child: Text(_actionError!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
            ),
          if (own.isLoading || broadcasts.isLoading)
            const Expanded(child: LoadingState())
          else if (own.hasError && broadcasts.hasError)
            Expanded(
              child: ErrorState(
                message: 'Could not load notifications: ${own.error}',
                onRetry: () {
                  ref.invalidate(ownNotificationsStreamProvider);
                  ref.invalidate(broadcastNotificationsProvider);
                },
              ),
            )
          else if (notifications.isEmpty)
            const Expanded(
              child: EmptyState(
                title: 'No notifications yet',
                subtitle: 'Announcements and updates will appear here.',
                icon: Icons.notifications_none_outlined,
              ),
            )
          else
            Expanded(
              child: ListView.separated(
                padding: const EdgeInsets.all(16),
                itemCount: notifications.length,
                separatorBuilder: (_, __) => const SizedBox(height: 8),
                itemBuilder: (_, index) {
                  final n = notifications[index];
                  return GlassCard(
                    child: ListTile(
                      leading: CircleAvatar(
                        backgroundColor: n.read
                            ? Colors.grey.withValues(alpha: 0.2)
                            : AppColors.primaryOrange.withValues(alpha: 0.15),
                        child: Icon(
                          n.read ? Icons.notifications_none : Icons.notifications_active,
                          color: n.read ? Colors.grey : AppColors.primaryOrange,
                        ),
                      ),
                      title: Text(n.title, style: TextStyle(fontWeight: n.read ? FontWeight.normal : FontWeight.w700)),
                      subtitle: Text(n.body),
                      trailing: n.read
                          ? const Icon(Icons.check, size: 18)
                          : _busy
                              ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                              : IconButton(
                                  tooltip: 'Mark read',
                                  icon: const Icon(Icons.check_circle_outline),
                                  onPressed: () => _markOne(context, n),
                                ),
                      onTap: () {
                        final route = n.route;
                        if (route.startsWith('/') && route != '/notifications') context.go(route);
                      },
                    ),
                  );
                },
              ),
            ),
        ],
      ),
    );
  }

  Future<void> _markOne(BuildContext context, AppNotification notification) async {
    setState(() {
      _busy = true;
      _actionError = null;
    });
    try {
      await ref.read(notificationsRepositoryProvider).markRead(notification.id);
      ref.invalidate(ownNotificationsStreamProvider);
      ref.invalidate(broadcastNotificationsProvider);
    } catch (e) {
      if (mounted) setState(() => _actionError = 'Could not update notification: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _markAll(BuildContext context, List<AppNotification> unread) async {
    setState(() {
      _busy = true;
      _actionError = null;
    });
    try {
      await ref
          .read(notificationsRepositoryProvider)
          .markAllRead(unread.map((n) => n.id));
      ref.invalidate(ownNotificationsStreamProvider);
      ref.invalidate(broadcastNotificationsProvider);
    } catch (e) {
      if (mounted) setState(() => _actionError = 'Could not update notifications: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }
}
