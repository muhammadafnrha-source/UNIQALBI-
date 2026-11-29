import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uniqalbi_design_system/design_system.dart';

import '../services/admin_api.dart';

class UniqSnapPage extends ConsumerStatefulWidget {
  const UniqSnapPage({super.key});

  @override
  ConsumerState<UniqSnapPage> createState() => _UniqSnapPageState();
}

class _UniqSnapPageState extends ConsumerState<UniqSnapPage> {
  late Future<Map<String, int>> _usageFuture;

  @override
  void initState() {
    super.initState();
    _usageFuture = _load();
  }

  int _readInt(dynamic value) {
    if (value is int) return value;
    if (value is num) return value.toInt();
    return int.tryParse('$value') ?? 0;
  }

  Future<Map<String, int>> _load() async {
    final res = await ref.read(adminApiProvider).get('/admin/uniqsnap/usage');
    final payload = res.data as Map<String, dynamic>;
    final data = (payload['data'] as Map?)?.cast<String, dynamic>() ?? {};
    final byStatusRaw = (data['byStatus'] as Map?)?.cast<String, dynamic>() ?? {};
    final byStatus = <String, int>{
      for (final entry in byStatusRaw.entries)
        entry.key: _readInt(entry.value),
    };
    byStatus['total'] = _readInt(data['total']);
    return byStatus;
  }

  void _refresh() {
    setState(() {
      _usageFuture = _load();
    });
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
                  'UniqSnap Management',
                  style: TextStyle(fontSize: 24, fontWeight: FontWeight.w700),
                ),
              ),
              IconButton(
                tooltip: 'Refresh',
                onPressed: _refresh,
                icon: const Icon(Icons.refresh),
              ),
            ],
          ),
          const SizedBox(height: 16),
          Expanded(
            child: FutureBuilder<Map<String, int>>(
              future: _usageFuture,
              builder: (ctx, snap) {
                if (snap.connectionState == ConnectionState.waiting) {
                  return const LoadingState();
                }
                if (snap.hasError) {
                  return ErrorState(
                    message: describeError(snap.error!),
                    onRetry: _refresh,
                  );
                }
                final stats = snap.data ?? {};
                if (stats.isEmpty) {
                  return const EmptyState(
                    title: 'No UniqSnap usage data',
                    icon: Icons.photo_library_outlined,
                  );
                }
                final entries = stats.entries.toList()
                  ..sort((a, b) {
                    if (a.key == 'total') return -1;
                    if (b.key == 'total') return 1;
                    return a.key.compareTo(b.key);
                  });
                return SingleChildScrollView(
                  child: Wrap(
                    spacing: 16,
                    runSpacing: 16,
                    children: entries
                        .map(
                          (e) => SizedBox(
                            width: 160,
                            child: GlassCard(
                              child: Padding(
                                padding: const EdgeInsets.all(12),
                                child: Column(
                                  children: [
                                    Text(
                                      '${e.value}',
                                      style: const TextStyle(
                                        fontSize: 24,
                                        fontWeight: FontWeight.w800,
                                      ),
                                    ),
                                    Text(
                                      e.key,
                                      style: const TextStyle(color: Colors.grey),
                                      textAlign: TextAlign.center,
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        )
                        .toList(),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}
