// Immutable audit trail (super admin / platform admin only).
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uniqalbi_design_system/design_system.dart';

import '../services/admin_api.dart';
import '../utils/admin_exporter.dart';

class AuditLogsPage extends ConsumerStatefulWidget {
  const AuditLogsPage({super.key});

  @override
  ConsumerState<AuditLogsPage> createState() => _AuditLogsPageState();
}

class _AuditLogsPageState extends ConsumerState<AuditLogsPage> {
  final _search = TextEditingController();
  bool _loading = true;
  String? _error;
  List<Map<String, dynamic>> _logs = [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  String _formatTimestamp(dynamic value) {
    if (value == null) return '';
    if (value is DateTime) return value.toLocal().toIso8601String();
    if (value is String) {
      final parsed = DateTime.tryParse(value);
      if (parsed != null) return parsed.toLocal().toIso8601String();
      return value;
    }
    if (value is Map) {
      final seconds = value['_seconds'] ?? value['seconds'];
      final nanos = value['_nanoseconds'] ?? value['nanoseconds'] ?? 0;
      if (seconds is num) {
        final dt = DateTime.fromMillisecondsSinceEpoch(
          seconds.toInt() * 1000 + (nanos is num ? nanos.toInt() ~/ 1000000 : 0),
          isUtc: true,
        );
        return dt.toLocal().toIso8601String();
      }
    }
    return '$value';
  }

  String _formatCell(dynamic value) {
    if (value == null) return '';
    if (value is Map || value is List) return '$value';
    return '$value';
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final query = _search.text.trim();
      final res = await ref.read(adminApiProvider).get(
        '/admin/audit-logs',
        queryParameters: {
          if (query.isNotEmpty) 'action': query,
        },
      );
      final payload = res.data as Map<String, dynamic>;
      final data = (payload['data'] as List?) ?? const [];
      final logs = data
          .whereType<Map>()
          .map((e) => e.cast<String, dynamic>())
          .toList();
      if (mounted) {
        setState(() {
          _logs = logs;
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

  Future<void> _export(List<Map<String, dynamic>> docs) async {
    try {
      final rows = docs.map((data) {
        return [
          _formatCell(data['id']),
          _formatCell(data['actorId']),
          _formatCell(data['action']),
          _formatCell(data['targetType']),
          _formatCell(data['targetId']),
          _formatTimestamp(data['createdAt']),
          _formatCell(data['details']),
        ];
      }).toList();
      await adminExporter.exportCsv(
        'uniqalbi_audit_logs.csv',
        ['id', 'actorId', 'action', 'targetType', 'targetId', 'createdAt', 'details'],
        rows,
      );
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Exported ${rows.length} audit rows')),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Export failed: ${describeError(e)}')),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final query = _search.text.trim().toLowerCase();
    final filtered = query.isEmpty
        ? _logs
        : _logs.where((data) {
            final action = '${data['action'] ?? ''}'.toLowerCase();
            final actor = '${data['actorId'] ?? ''}'.toLowerCase();
            final target = '${data['targetId'] ?? ''}'.toLowerCase();
            return action.contains(query) ||
                actor.contains(query) ||
                target.contains(query);
          }).toList();

    return Padding(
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
                'Audit Logs',
                style: TextStyle(fontSize: 24, fontWeight: FontWeight.w700),
              ),
              IconButton(
                tooltip: 'Refresh',
                onPressed: _load,
                icon: const Icon(Icons.refresh),
              ),
              SizedBox(
                width: 260,
                child: TextField(
                  controller: _search,
                  onChanged: (_) => setState(() {}),
                  onSubmitted: (_) => _load(),
                  decoration: const InputDecoration(
                    hintText: 'Search action, actor, target',
                    prefixIcon: Icon(Icons.search),
                    border: OutlineInputBorder(),
                  ),
                ),
              ),
              ElevatedButton.icon(
                onPressed: _loading ? null : _load,
                icon: const Icon(Icons.filter_alt),
                label: const Text('Apply'),
              ),
            ],
          ),
          const SizedBox(height: 16),
          Expanded(
            child: _loading
                ? const LoadingState()
                : _error != null
                    ? ErrorState(message: _error!, onRetry: _load)
                    : filtered.isEmpty
                        ? const EmptyState(
                            title: 'No audit entries',
                            icon: Icons.history_toggle_off,
                          )
                        : Column(
                            children: [
                              Align(
                                alignment: Alignment.centerRight,
                                child: TextButton.icon(
                                  onPressed: () => _export(filtered),
                                  icon: const Icon(Icons.download),
                                  label: const Text('Export CSV'),
                                ),
                              ),
                              Expanded(
                                child: ListView.builder(
                                  itemCount: filtered.length,
                                  itemBuilder: (_, i) {
                                    final data = filtered[i];
                                    final createdAt = _formatTimestamp(
                                      data['createdAt'],
                                    );
                                    return GlassCard(
                                      child: ListTile(
                                        leading: const Icon(
                                          Icons.history,
                                          color: Color(0xFFFF6B00),
                                        ),
                                        title: Text(
                                          '${data['action'] ?? data['id'] ?? 'audit'}',
                                        ),
                                        subtitle: Text(
                                          'Actor: ${data['actorId'] ?? 'system'} • '
                                          'Target: ${data['targetType'] ?? ''}/${data['targetId'] ?? ''}',
                                        ),
                                        trailing: Text(
                                          createdAt,
                                          style: const TextStyle(
                                            fontSize: 11,
                                            color: Colors.grey,
                                          ),
                                        ),
                                      ),
                                    );
                                  },
                                ),
                              ),
                            ],
                          ),
          ),
        ],
      ),
    );
  }
}
