// Inbox writes go through the Worker; reads are Firestore snapshots plus a
// one-shot Worker query for legacy global broadcasts (see report).
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uniqalbi_api_client/api_client.dart';
import 'package:uniqalbi_shared_models/shared_models.dart';

import 'api_client_provider.dart';
import 'worker_data.dart';

class NotificationsRepository {
  NotificationsRepository(this._api);

  final ApiClient _api;

  Future<void> markRead(String id) async {
    await _api.patch('/api/notifications/${Uri.encodeComponent(id)}/read');
  }

  Future<void> markAllRead(Iterable<String> ids) async {
    for (final id in ids) {
      await markRead(id);
    }
  }

  /// The Worker's GET /api/notifications includes both user-targeted docs and
  /// true broadcasts; only the latter are needed here because targeted docs
  /// arrive through the Firestore stream. This is a one-shot load, not polling.
  Future<List<AppNotification>> fetchBroadcasts() async {
    final response = await _api.get('/api/notifications');
    final rows = workerDocs((response.data as Map?)?['data']);
    return rows
        .where((row) {
          final userId = row['userId'] as String? ?? '';
          return userId.isEmpty;
        })
        .map(appNotificationFromWorker)
        .toList();
  }
}

AppNotification appNotificationFromWorker(Map<String, dynamic> row) {
  return AppNotification(
    id: '${row['id'] ?? ''}',
    userId: '${row['userId'] ?? ''}',
    title: '${row['title'] ?? ''}',
    body: '${row['body'] ?? ''}',
    type: '${row['type'] ?? 'system'}',
    route: '${row['route'] ?? ''}',
    targetId: '${row['targetId'] ?? ''}',
    read: row['read'] == true,
    createdAt: DateTime.tryParse('${row['createdAt'] ?? ''}'),
  );
}

final notificationsRepositoryProvider = Provider<NotificationsRepository>((ref) {
  return NotificationsRepository(ref.watch(apiClientProvider));
});

final broadcastNotificationsProvider = FutureProvider<List<AppNotification>>((ref) {
  return ref.watch(notificationsRepositoryProvider).fetchBroadcasts();
});
