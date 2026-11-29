// R2/ephemeral media monitoring, quotas and failed-deletion retries.
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uniqalbi_design_system/design_system.dart';

import '../services/admin_api.dart';

class StoragePage extends ConsumerStatefulWidget {
  const StoragePage({super.key});

  @override
  ConsumerState<StoragePage> createState() => _StoragePageState();
}

class _StoragePageState extends ConsumerState<StoragePage> {
  Map<String, dynamic>? _usage;
  String? _error;
  bool _loading = true;
  DateTime? _lastRefreshed;

  @override
  void initState() {
    super.initState();
    _load();
  }

  String _formatTime(DateTime dt) {
    final local = dt.toLocal();
    String two(int n) => n.toString().padLeft(2, '0');
    return '${local.year}-${two(local.month)}-${two(local.day)} ${two(local.hour)}:${two(local.minute)}:${two(local.second)}';
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final res = await ref.read(adminApiProvider).get('/admin/uniqsnap/usage');
      final data = res.data as Map<String, dynamic>;
      if (mounted) {
        setState(() {
          _usage = (data['data'] as Map?)?.cast<String, dynamic>() ?? {};
          _lastRefreshed = DateTime.now();
          _loading = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = describeError(e);
          _loading = false;
        });
      }
    }
  }

  Future<void> _confirmAndRetry(String snapId) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Retry deletion?'),
        content: Text(
          'Retry deletion for snap "$snapId"? This will ask the server to reprocess the deletion job.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Retry'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    await _retry(snapId);
  }

  Future<void> _retry(String snapId) async {
    try {
      await ref
          .read(adminApiProvider)
          .post('/admin/uniqsnap/$snapId/retry-deletion');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Deletion retried')),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Retry failed: ${describeError(e)}')),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Expanded(
                child: Text(
                  'Storage & Media',
                  style: TextStyle(fontSize: 24, fontWeight: FontWeight.w700),
                ),
              ),
              if (_lastRefreshed != null)
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: Text(
                    'Last refreshed: ${_formatTime(_lastRefreshed!)}',
                    style: const TextStyle(color: Colors.grey, fontSize: 12),
                  ),
                ),
              IconButton(
                tooltip: 'Refresh',
                onPressed: _load,
                icon: const Icon(Icons.refresh),
              ),
            ],
          ),
          const SizedBox(height: 16),
          if (_loading)
            const Expanded(child: LoadingState())
          else if (_error != null)
            Expanded(child: ErrorState(message: _error!, onRetry: _load))
          else ...[
            Wrap(
              spacing: 12,
              runSpacing: 12,
              children: [
                SizedBox(
                  width: 180,
                  child: GlassCard(
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Icon(Icons.storage, color: Color(0xFFFF6B00)),
                          const SizedBox(height: 8),
                          Text(
                            '${_usage?['total'] ?? 0}',
                            style: const TextStyle(
                              fontSize: 22,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          const Text(
                            'Total snaps',
                            style: TextStyle(color: Colors.grey),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                ...((_usage?['byStatus'] as Map?) ?? {}).entries.map(
                  (e) => SizedBox(
                    width: 160,
                    child: GlassCard(
                      child: Padding(
                        padding: const EdgeInsets.all(16),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              '${e.value}',
                              style: const TextStyle(
                                fontSize: 22,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            Text(
                              '${e.key}',
                              style: const TextStyle(color: Colors.grey),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 20),
            const Text(
              'Pending deletion jobs',
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 8),
            Expanded(
              child: StreamBuilder<QuerySnapshot>(
                stream: FirebaseFirestore.instance
                    .collection('deletion_jobs')
                    .where('status', whereIn: ['pending', 'failed'])
                    .limit(100)
                    .snapshots(),
                builder: (ctx, snap) {
                  if (snap.connectionState == ConnectionState.waiting) {
                    return const LoadingState();
                  }
                  if (snap.hasError) {
                    return ErrorState(message: describeError(snap.error!));
                  }
                  final docs = snap.data?.docs ?? const [];
                  if (docs.isEmpty) {
                    return const EmptyState(
                      title: 'No pending deletions',
                      icon: Icons.delete_sweep_outlined,
                    );
                  }
                  return ListView.builder(
                    itemCount: docs.length,
                    itemBuilder: (_, i) {
                      final d = docs[i];
                      final raw = d.data();
                      final data = raw is Map<String, dynamic>
                          ? raw
                          : raw is Map
                              ? raw.cast<String, dynamic>()
                              : <String, dynamic>{};
                      final snapId = '${data['targetId'] ?? ''}';
                      return GlassCard(
                        child: ListTile(
                          leading: const Icon(Icons.delete_forever_outlined),
                          title: Text(snapId.isEmpty ? d.id : snapId),
                          subtitle: Text(
                            '${data['status'] ?? 'unknown'} • attempts ${data['attempts'] ?? 0}',
                          ),
                          trailing: TextButton(
                            onPressed:
                                snapId.isEmpty ? null : () => _confirmAndRetry(snapId),
                            child: const Text('Retry'),
                          ),
                        ),
                      );
                    },
                  );
                },
              ),
            ),
          ],
        ],
      ),
    );
  }
}
