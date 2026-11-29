// Content moderation queue: review reports through audited Worker endpoints.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uniqalbi_design_system/design_system.dart';
import '../services/admin_api.dart';

class ModerationPage extends ConsumerStatefulWidget {
  const ModerationPage({super.key});

  @override
  ConsumerState<ModerationPage> createState() => _ModerationPageState();
}

class _ModerationPageState extends ConsumerState<ModerationPage> {
  static const _filters = ['pending', 'escalated', 'actioned', 'dismissed', 'all'];

  String _filter = 'pending';
  List<Map<String, dynamic>> _reports = const [];
  String? _error;
  bool _loading = true;
  String? _busyId;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load({bool showLoading = true}) async {
    setState(() {
      if (showLoading) _loading = true;
      _error = null;
    });
    try {
      final res = await ref.read(adminApiProvider).get(
            '/admin/documents/community_reports',
            queryParameters: _filter == 'all' ? null : {'status': _filter},
          );
      final reports = _parseDocs(res.data);
      if (!mounted) return;
      setState(() {
        _reports = reports;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = describeError(e);
        _loading = false;
      });
    }
  }

  Future<void> _updateReport(Map<String, dynamic> report, String status) async {
    final id = '${report['id'] ?? ''}';
    if (id.isEmpty || _busyId != null) return;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(_confirmTitle(status)),
        content: Text('Report ${_shortId(id)} will be marked as $status.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Confirm')),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    setState(() => _busyId = id);
    try {
      await ref.read(adminApiProvider).patch(
            '/admin/documents/community_reports/${Uri.encodeComponent(id)}',
            data: {
              'status': status,
              'reviewedAt': DateTime.now().toUtc().toIso8601String(),
            },
          );
      if (!mounted) return;
      setState(() => _applyStatus(id, status));
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Report $status')),
      );
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Update failed: ${describeError(e)}')),
        );
      }
    } finally {
      if (mounted) setState(() => _busyId = null);
    }
  }

  Future<void> _removePost(Map<String, dynamic> report) async {
    final postId = '${report['targetId'] ?? ''}';
    final reportId = '${report['id'] ?? ''}';
    if (postId.isEmpty || _busyId != null) return;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Remove reported post?'),
        content: const Text(
          'This removes the post from the community and marks the report as actioned.',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: FilledButton.styleFrom(backgroundColor: Colors.redAccent),
            child: const Text('Remove post'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    setState(() => _busyId = reportId.isNotEmpty ? reportId : postId);
    try {
      await ref.read(adminApiProvider).post(
            '/admin/community/posts/${Uri.encodeComponent(postId)}/remove',
          );
      if (reportId.isNotEmpty) {
        await ref.read(adminApiProvider).patch(
              '/admin/documents/community_reports/${Uri.encodeComponent(reportId)}',
              data: {
                'status': 'actioned',
                'reviewedAt': DateTime.now().toUtc().toIso8601String(),
              },
            );
      }
      if (!mounted) return;
      if (reportId.isNotEmpty) setState(() => _applyStatus(reportId, 'actioned'));
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Post removed and report marked actioned')),
      );
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not remove post: ${describeError(e)}')),
        );
      }
    } finally {
      if (mounted) setState(() => _busyId = null);
    }
  }

  /// Reflects a successful status change without reloading the whole queue.
  void _applyStatus(String id, String status) {
    final index = _reports.indexWhere((r) => '${r['id']}' == id);
    if (index < 0) return;
    if (_filter == 'all' || _filter == status) {
      _reports[index] = Map<String, dynamic>.from(_reports[index])..['status'] = status;
    } else {
      _reports.removeAt(index);
    }
  }

  static String _confirmTitle(String status) {
    if (status == 'dismissed') return 'Dismiss report?';
    if (status == 'escalated') return 'Escalate report?';
    return 'Mark report $status?';
  }

  static String _shortId(String id) => id.length > 8 ? id.substring(0, 8) : id;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(children: [
            const Text('Content Moderation', style: TextStyle(fontSize: 24, fontWeight: FontWeight.w700)),
            const Spacer(),
            DropdownButton<String>(
              value: _filter,
              items: _filters
                  .map((s) => DropdownMenuItem(value: s, child: Text(s)))
                  .toList(),
              onChanged: (v) {
                if (v == null || v == _filter) return;
                setState(() => _filter = v);
                _load();
              },
            ),
            const SizedBox(width: 8),
            IconButton(
              tooltip: 'Refresh',
              onPressed: () => _load(),
              icon: const Icon(Icons.refresh),
            ),
          ]),
          const SizedBox(height: 16),
          Expanded(
            child: _loading
                ? const LoadingState()
                : _error != null
                    ? ErrorState(
                        message: 'Could not load reports: $_error',
                        onRetry: () => _load(),
                      )
                    : _reports.isEmpty
                        ? const EmptyState(
                            title: 'Queue is clear',
                            subtitle: 'No reports match this filter',
                            icon: Icons.verified_user_outlined,
                          )
                        : ListView.separated(
                            itemCount: _reports.length,
                            separatorBuilder: (_, __) => const SizedBox(height: 8),
                            itemBuilder: (_, i) {
                              final report = _reports[i];
                              final id = '${report['id'] ?? ''}';
                              final targetId = '${report['targetId'] ?? ''}';
                              final targetType = '${report['targetType'] ?? 'content'}';
                              final status = '${report['status'] ?? 'pending'}';
                              final busy = _busyId == id || _busyId == targetId;
                              return GlassCard(
                                child: Padding(
                                  padding: const EdgeInsets.all(12),
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        '$targetType • ${report['reason'] ?? 'no reason'}',
                                        style: const TextStyle(fontWeight: FontWeight.w700),
                                      ),
                                      const SizedBox(height: 4),
                                      Text('Target: $targetId', style: const TextStyle(color: Colors.grey, fontSize: 12)),
                                      Text('Reporter: ${report['reporterId'] ?? ''} • Status: $status',
                                          style: const TextStyle(color: Colors.grey, fontSize: 12)),
                                      const SizedBox(height: 8),
                                      if (busy)
                                        const SizedBox(
                                          width: 24,
                                          height: 24,
                                          child: CircularProgressIndicator(strokeWidth: 2),
                                        )
                                      else
                                        Wrap(spacing: 8, children: [
                                          if (targetType == 'post' && targetId.isNotEmpty)
                                            OutlinedButton.icon(
                                              onPressed: () => _removePost(report),
                                              icon: const Icon(Icons.delete_outline),
                                              label: const Text('Remove post'),
                                            ),
                                          OutlinedButton.icon(
                                            onPressed: () => _updateReport(report, 'actioned'),
                                            icon: const Icon(Icons.check_circle_outline),
                                            label: const Text('Actioned'),
                                          ),
                                          OutlinedButton.icon(
                                            onPressed: () => _updateReport(report, 'dismissed'),
                                            icon: const Icon(Icons.close),
                                            label: const Text('Dismiss'),
                                          ),
                                          OutlinedButton.icon(
                                            onPressed: () => _updateReport(report, 'escalated'),
                                            icon: const Icon(Icons.flag),
                                            label: const Text('Escalate'),
                                          ),
                                        ]),
                                    ],
                                  ),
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

/// Accepts the flat documents returned by the admin API, with a fallback for
/// raw Firestore documents ({name, fields}) in case an endpoint is not parsed.
List<Map<String, dynamic>> _parseDocs(dynamic body) {
  final payload = body is List ? body : (body is Map ? body['data'] : null);
  if (payload is! List) return const [];
  return payload.whereType<Map>().map(_normalizeDoc).toList();
}

Map<String, dynamic> _normalizeDoc(Map raw) {
  final rawFields = raw['fields'];
  final source = rawFields is Map ? rawFields : raw;
  final out = <String, dynamic>{};
  source.forEach((key, value) {
    out['$key'] = _plainValue(value);
  });
  final id = raw['id'] ?? (raw['name'] is String ? (raw['name'] as String).split('/').last : null);
  if (id != null) out['id'] = '$id';
  return out;
}

dynamic _plainValue(dynamic value) {
  if (value is! Map) return value;
  if (value.containsKey('stringValue')) return value['stringValue'];
  if (value.containsKey('integerValue')) return int.tryParse('${value['integerValue']}') ?? 0;
  if (value.containsKey('doubleValue')) return num.tryParse('${value['doubleValue']}') ?? 0.0;
  if (value.containsKey('booleanValue')) return value['booleanValue'] == true;
  if (value.containsKey('timestampValue')) return value['timestampValue'];
  if (value.containsKey('referenceValue')) return value['referenceValue'];
  if (value.containsKey('geoPointValue')) return value['geoPointValue'];
  if (value.containsKey('nullValue')) return null;
  if (value['arrayValue'] is Map) {
    final values = (value['arrayValue'] as Map)['values'];
    if (values is List) return values.map(_plainValue).toList();
    return const [];
  }
  if (value['mapValue'] is Map) {
    final fields = (value['mapValue'] as Map)['fields'];
    if (fields is Map) {
      return fields.map<String, dynamic>((k, v) => MapEntry('$k', _plainValue(v)));
    }
    return <String, dynamic>{};
  }
  return value;
}
