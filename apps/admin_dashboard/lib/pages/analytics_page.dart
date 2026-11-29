// Analytics & reports with live charts and CSV/PDF export.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uniqalbi_design_system/design_system.dart';

import '../services/admin_api.dart';
import '../utils/admin_exporter.dart';
import '../widgets/charts.dart';

const _collections = [
  'users',
  'universities',
  'food_orders',
  'transport_bookings',
  'accommodation_requests',
  'medical_appointments',
  'job_applications',
  'community_posts',
  'uniqsnap',
  'support_tickets',
];

class AnalyticsPage extends ConsumerStatefulWidget {
  const AnalyticsPage({super.key});

  @override
  ConsumerState<AnalyticsPage> createState() => _AnalyticsPageState();
}

class _AnalyticsPageState extends ConsumerState<AnalyticsPage> {
  Map<String, int> _counts = {};
  bool _loading = true;
  String? _error;
  String _exportCollection = 'food_orders';
  bool _exporting = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  int _readInt(dynamic value) {
    if (value is int) return value;
    if (value is num) return value.toInt();
    return int.tryParse('$value') ?? 0;
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final res = await ref.read(adminApiProvider).get('/admin/analytics/summary');
      final payload = res.data as Map<String, dynamic>;
      final data = (payload['data'] as Map?)?.cast<String, dynamic>() ?? {};
      final counts = <String, int>{
        for (final name in _collections) name: _readInt(data[name]),
      };
      if (mounted) {
        setState(() {
          _counts = counts;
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

  List<List<dynamic>> _flattenDocs(List<dynamic> docs) {
    final keySet = <String>{};
    final maps = <Map<String, dynamic>>[];
    for (final doc in docs) {
      if (doc is! Map) continue;
      final map = doc.cast<String, dynamic>();
      maps.add(map);
      keySet.addAll(map.keys.where((k) => k != 'id'));
    }
    final headers = ['id', ...keySet.toList()..sort()];
    final rows = maps.map((data) {
      return headers.map((h) => data[h] ?? '').toList();
    }).toList();
    return [headers, ...rows];
  }

  Future<void> _exportCsv() async {
    setState(() => _exporting = true);
    try {
      final api = ref.read(adminApiProvider);
      final allDocs = <dynamic>[];
      String? cursor;
      do {
        final res = await api.get(
          '/admin/analytics/export/$_exportCollection',
          queryParameters: {
            if (cursor != null && cursor.isNotEmpty) 'cursor': cursor,
          },
        );
        final payload = res.data as Map<String, dynamic>;
        final page = (payload['data'] as List?) ?? const [];
        allDocs.addAll(page);
        final next = payload['nextCursor'];
        cursor = next == null || '$next'.isEmpty ? null : '$next';
      } while (cursor != null);

      final flattened = _flattenDocs(allDocs);
      final headers = (flattened.first).cast<String>();
      final rows = flattened.skip(1).map((r) => r.cast<dynamic>()).toList();
      await adminExporter.exportCsv(
        'uniqalbi_$_exportCollection.csv',
        headers,
        rows,
      );
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Exported ${rows.length} rows')),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Export failed: ${describeError(e)}')),
        );
      }
    } finally {
      if (mounted) setState(() => _exporting = false);
    }
  }

  Future<void> _exportPdf() async {
    try {
      final lines = _counts.entries.map((e) => '${e.key}: ${e.value}').toList();
      lines.insert(0, 'Generated: ${DateTime.now().toIso8601String()}');
      await adminExporter.exportPdf(
        'uniqalbi_analytics.pdf',
        'UniQalbi Analytics Summary',
        lines,
      );
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('PDF exported')),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('PDF failed: ${describeError(e)}')),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      padding: const EdgeInsets.all(24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 12,
            runSpacing: 12,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              const Text(
                'Analytics & Reports',
                style: TextStyle(fontSize: 24, fontWeight: FontWeight.w700),
              ),
              IconButton(
                tooltip: 'Refresh',
                onPressed: _load,
                icon: const Icon(Icons.refresh),
              ),
              DropdownButton<String>(
                value: _exportCollection,
                items: _collections
                    .map((c) => DropdownMenuItem(value: c, child: Text(c)))
                    .toList(),
                onChanged: _exporting
                    ? null
                    : (v) => setState(
                          () => _exportCollection = v ?? 'food_orders',
                        ),
              ),
              ElevatedButton.icon(
                onPressed: _exporting ? null : _exportCsv,
                icon: _exporting
                    ? const SizedBox(
                        width: 14,
                        height: 14,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.download),
                label: const Text('Export CSV'),
              ),
              OutlinedButton.icon(
                onPressed: _exportPdf,
                icon: const Icon(Icons.picture_as_pdf),
                label: const Text('Export PDF'),
              ),
            ],
          ),
          const SizedBox(height: 20),
          if (_loading)
            const LoadingState()
          else if (_error != null)
            ErrorState(message: _error!, onRetry: _load)
          else if (_counts.values.every((count) => count == 0))
            const EmptyState(
              title: 'No analytics data yet',
              subtitle: 'Records will appear here once the platform has activity.',
              icon: Icons.bar_chart_outlined,
            )
          else ...[
            Wrap(
              spacing: 12,
              runSpacing: 12,
              children: _counts.entries
                  .map(
                    (e) => SizedBox(
                      width: 170,
                      child: GlassCard(
                        child: Padding(
                          padding: const EdgeInsets.all(12),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                '${e.value}',
                                style: const TextStyle(
                                  fontSize: 22,
                                  fontWeight: FontWeight.w800,
                                  color: Color(0xFFFF6B00),
                                ),
                              ),
                              Text(
                                e.key,
                                style: const TextStyle(
                                  color: Colors.grey,
                                  fontSize: 12,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  )
                  .toList(),
            ),
            const SizedBox(height: 24),
            const Text(
              'Records by collection',
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 12),
            AdminCharts(data: _counts),
          ],
        ],
      ),
    );
  }
}
