import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uniqalbi_design_system/design_system.dart';

import '../services/admin_api.dart';

class OverviewPage extends ConsumerStatefulWidget {
  const OverviewPage({super.key});

  @override
  ConsumerState<OverviewPage> createState() => _OverviewPageState();
}

class _OverviewPageState extends ConsumerState<OverviewPage> {
  late Future<Map<String, int>> _statsFuture;

  @override
  void initState() {
    super.initState();
    _statsFuture = _loadStats();
  }

  Future<Map<String, int>> _loadStats() async {
    final res = await ref.read(adminApiProvider).get('/admin/analytics/summary');
    final payload = res.data as Map<String, dynamic>;
    final data = (payload['data'] as Map?)?.cast<String, dynamic>() ?? {};
    int readInt(String key) {
      final value = data[key];
      if (value is int) return value;
      if (value is num) return value.toInt();
      return int.tryParse('$value') ?? 0;
    }

    return {
      'universities': readInt('universities'),
      'users': readInt('users'),
      'food_orders': readInt('food_orders'),
      'support_tickets': readInt('support_tickets'),
    };
  }

  void _refresh() {
    setState(() {
      _statsFuture = _loadStats();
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
                  'Dashboard Overview',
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
          const SizedBox(height: 20),
          Expanded(
            child: FutureBuilder<Map<String, int>>(
              future: _statsFuture,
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
                final s = snap.data ?? {};
                if (s.values.every((value) => value == 0)) {
                  return const EmptyState(
                    title: 'No platform activity yet',
                    subtitle: 'Universities, users and orders will appear here once data is available.',
                    icon: Icons.insights_outlined,
                  );
                }
                final stats = [
                  ('Universities', '${s['universities'] ?? 0}', Icons.school),
                  ('Users', '${s['users'] ?? 0}', Icons.people),
                  ('Food Orders', '${s['food_orders'] ?? 0}', Icons.restaurant),
                  (
                    'Support Tickets',
                    '${s['support_tickets'] ?? 0}',
                    Icons.support_agent,
                  ),
                ];
                return SingleChildScrollView(
                  child: Wrap(
                    spacing: 16,
                    runSpacing: 16,
                    children: stats
                        .map(
                          (st) => SizedBox(
                            width: 220,
                            child: GlassCard(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Icon(st.$3, color: const Color(0xFFFF6B00)),
                                  const SizedBox(height: 8),
                                  Text(
                                    st.$2,
                                    style: const TextStyle(
                                      fontSize: 24,
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                                  Text(
                                    st.$1,
                                    style: const TextStyle(color: Colors.grey),
                                  ),
                                ],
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
