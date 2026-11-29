// Send push + in-app notifications through the Worker FCM service.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uniqalbi_design_system/design_system.dart';
import '../services/admin_api.dart';

class NotificationsPage extends ConsumerStatefulWidget {
  const NotificationsPage({super.key});

  @override
  ConsumerState<NotificationsPage> createState() => _NotificationsPageState();
}

class _NotificationsPageState extends ConsumerState<NotificationsPage> {
  final _title = TextEditingController();
  final _body = TextEditingController();
  final _targetValue = TextEditingController();
  final _userIds = TextEditingController();
  String _target = 'all';
  bool _sending = false;
  String? _result;

  final List<Map<String, dynamic>> _history = <Map<String, dynamic>>[];
  bool _historyLoading = true;
  String? _historyError;

  @override
  void initState() {
    super.initState();
    _loadHistory();
  }

  @override
  void dispose() {
    _title.dispose();
    _body.dispose();
    _targetValue.dispose();
    _userIds.dispose();
    super.dispose();
  }

  static List<Map<String, dynamic>> _rowsFrom(dynamic response) {
    final payload = response is Map ? response['data'] : null;
    final rows = payload is List ? payload : const <dynamic>[];
    return rows.whereType<Map>().map((row) => Map<String, dynamic>.from(row)).toList();
  }

  Future<void> _loadHistory() async {
    setState(() {
      _historyLoading = true;
      _historyError = null;
    });
    try {
      final res = await ref.read(adminApiProvider).get('/api/notifications/admin/history');
      final rows = _rowsFrom(res.data);
      if (!mounted) return;
      setState(() {
        _history
          ..clear()
          ..addAll(rows);
        _historyLoading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _historyError = describeError(e);
        _historyLoading = false;
      });
    }
  }

  Future<void> _send() async {
    final title = _title.text.trim();
    final body = _body.text.trim();
    if (title.isEmpty || body.isEmpty) {
      setState(() => _result = 'Title and body are required');
      return;
    }
    final targetValue = _targetValue.text.trim();
    if (_target != 'all' && targetValue.isEmpty) {
      setState(() => _result = 'A role or university ID is required for targeted sends');
      return;
    }
    final userIds = _userIds.text
        .split(',')
        .map((s) => s.trim())
        .where((s) => s.isNotEmpty)
        .toList();
    final isBroadcast = _target == 'all' && userIds.isEmpty;
    if (isBroadcast) {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Send to everyone?'),
          content: const Text(
            'This broadcasts the notification to every user. Continue?',
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Broadcast')),
          ],
        ),
      );
      if (confirmed != true || !mounted) return;
    }

    setState(() {
      _sending = true;
      _result = null;
    });
    try {
      final payload = <String, dynamic>{
        'title': title,
        'body': body,
        if (_target == 'university') 'targetUniversityId': targetValue,
        if (_target == 'role') 'targetRole': targetValue,
        if (userIds.isNotEmpty) 'userIds': userIds,
      };
      final res = await ref.read(adminApiProvider).post('/api/notifications/send', data: payload);
      final data = res.data is Map ? (res.data as Map)['data'] : null;
      final sent = data is Map ? data : const <dynamic, dynamic>{};
      final recipients = sent['recipients'];
      final id = sent['id'];
      final summary = recipients == null
          ? 'Sent as a broadcast to all users'
          : 'Sent to $recipients recipient${recipients == 1 ? '' : 's'}';
      if (!mounted) return;
      setState(() => _result = '$summary${id != null ? ' (id: $id)' : ''}');
      _title.clear();
      _body.clear();
      _targetValue.clear();
      _userIds.clear();
      await _loadHistory();
    } catch (e) {
      if (mounted) setState(() => _result = 'Failed: ${describeError(e)}');
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  Widget _sendTab() {
    return SingleChildScrollView(
      padding: const EdgeInsets.all(24),
      child: Align(
        alignment: Alignment.topCenter,
        child: SizedBox(
          width: 620,
          child: GlassCard(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text('Send Notification', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700)),
                const SizedBox(height: 20),
                TextField(
                  controller: _title,
                  decoration: const InputDecoration(labelText: 'Title', border: OutlineInputBorder()),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _body,
                  maxLines: 3,
                  decoration: const InputDecoration(labelText: 'Message', border: OutlineInputBorder()),
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<String>(
                  value: _target,
                  items: const ['all', 'university', 'role']
                      .map((t) => DropdownMenuItem(value: t, child: Text('Target: $t')))
                      .toList(),
                  onChanged: (v) => setState(() => _target = v ?? 'all'),
                  decoration: const InputDecoration(border: OutlineInputBorder()),
                ),
                if (_target != 'all') ...[
                  const SizedBox(height: 12),
                  TextField(
                    controller: _targetValue,
                    decoration: InputDecoration(
                      labelText: _target == 'role' ? 'Role (e.g. student)' : 'University ID',
                      border: const OutlineInputBorder(),
                      helperText: 'The server resolves this to real user IDs',
                    ),
                  ),
                ],
                const SizedBox(height: 12),
                TextField(
                  controller: _userIds,
                  decoration: const InputDecoration(
                    labelText: 'Specific user IDs (comma separated)',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 20),
                ElevatedButton.icon(
                  onPressed: _sending ? null : _send,
                  icon: _sending
                      ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                      : const Icon(Icons.send),
                  label: const Text('Send'),
                ),
                if (_result != null) ...[
                  const SizedBox(height: 16),
                  Text(
                    _result!,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: _result!.startsWith('Failed') ? Colors.redAccent : Colors.green,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _historyTab() {
    if (_historyLoading) return const LoadingState();
    if (_historyError != null) {
      return ErrorState(
        message: 'Could not load notification history: $_historyError',
        onRetry: _loadHistory,
      );
    }
    if (_history.isEmpty) {
      return const EmptyState(
        title: 'No notifications sent yet',
        subtitle: 'Notifications you send will appear here',
        icon: Icons.history_toggle_off_outlined,
      );
    }
    return RefreshIndicator(
      onRefresh: _loadHistory,
      child: ListView.separated(
        itemCount: _history.length,
        separatorBuilder: (_, __) => const SizedBox(height: 8),
        itemBuilder: (_, i) {
          final item = _history[i];
          final type = '${item['targetType'] ?? ''}';
          final target = '${item['target'] ?? ''}';
          final count = item['recipientCount'];
          final createdAt = '${item['createdAt'] ?? ''}';
          final details = <String>[
            if (type.isNotEmpty) type,
            if (target.isNotEmpty) target,
            if (count != null) '$count recipient(s)',
            if (createdAt.isNotEmpty) createdAt,
          ].join(' • ');
          return GlassCard(
            child: ListTile(
              leading: const Icon(Icons.notifications_active_outlined, color: Color(0xFFFF6B00)),
              title: Text('${item['title'] ?? ''}'),
              subtitle: Text('${item['body'] ?? ''}\n$details'),
              isThreeLine: true,
            ),
          );
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 2,
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('Notifications', style: TextStyle(fontSize: 24, fontWeight: FontWeight.w700)),
            const SizedBox(height: 12),
            const TabBar(tabs: [
              Tab(text: 'Send', icon: Icon(Icons.send)),
              Tab(text: 'History', icon: Icon(Icons.history)),
            ]),
            Expanded(child: TabBarView(children: [_sendTab(), _historyTab()])),
          ],
        ),
      ),
    );
  }
}
