// Food order queue: reads and updates orders through audited Worker endpoints.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uniqalbi_design_system/design_system.dart';
import '../services/admin_api.dart';

class FoodOrdersPage extends ConsumerStatefulWidget {
  const FoodOrdersPage({super.key});

  @override
  ConsumerState<FoodOrdersPage> createState() => _FoodOrdersPageState();
}

class _FoodOrdersPageState extends ConsumerState<FoodOrdersPage> {
  static const _statuses = [
    'pending',
    'confirmed',
    'preparing',
    'ready_for_collection',
    'completed',
    'cancelled',
    'rejected',
  ];
  static const _filters = ['all', ..._statuses];

  String _statusFilter = 'all';
  List<Map<String, dynamic>> _orders = const [];
  String? _error;
  bool _loading = true;
  String? _updatingId;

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
            '/admin/food/orders',
            queryParameters: _statusFilter == 'all' ? null : {'status': _statusFilter},
          );
      final orders = _parseDocs(res.data);
      if (!mounted) return;
      setState(() {
        _orders = orders;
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

  Future<void> _changeStatus(Map<String, dynamic> order, String next) async {
    final id = '${order['id'] ?? ''}';
    final current = '${order['status'] ?? 'pending'}';
    if (id.isEmpty || next == current || _updatingId != null) return;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Change order status?'),
        content: Text('Change order #${_shortId(id)} from ${_label(current)} to ${_label(next)}?'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Change')),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    setState(() => _updatingId = id);
    try {
      await ref.read(adminApiProvider).patch(
            '/admin/documents/food_orders/${Uri.encodeComponent(id)}',
            data: {'status': next},
          );
      if (!mounted) return;
      setState(() {
        final index = _orders.indexWhere((o) => '${o['id']}' == id);
        if (index < 0) return;
        if (_statusFilter == 'all' || _statusFilter == next) {
          _orders[index] = Map<String, dynamic>.from(_orders[index])..['status'] = next;
        } else {
          _orders.removeAt(index);
        }
      });
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Order status set to ${_label(next)}')),
      );
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Status update failed: ${describeError(e)}')),
        );
      }
    } finally {
      if (mounted) setState(() => _updatingId = null);
    }
  }

  static String _label(String value) {
    if (value == 'all') return 'All statuses';
    final words = value.replaceAll('_', ' ');
    return words.isEmpty ? words : words[0].toUpperCase() + words.substring(1);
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
            const Text('Food Orders', style: TextStyle(fontSize: 24, fontWeight: FontWeight.w700)),
            const Spacer(),
            DropdownButton<String>(
              value: _statusFilter,
              items: _filters
                  .map((s) => DropdownMenuItem(value: s, child: Text(_label(s))))
                  .toList(),
              onChanged: (v) {
                if (v == null || v == _statusFilter) return;
                setState(() => _statusFilter = v);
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
                        message: 'Could not load food orders: $_error',
                        onRetry: () => _load(),
                      )
                    : _orders.isEmpty
                        ? const EmptyState(
                            title: 'No orders',
                            subtitle: 'No food orders match this filter',
                            icon: Icons.receipt_long_outlined,
                          )
                        : ListView.separated(
                            itemCount: _orders.length,
                            separatorBuilder: (_, __) => const SizedBox(height: 8),
                            itemBuilder: (_, i) {
                              final order = _orders[i];
                              final id = '${order['id'] ?? ''}';
                              final status = '${order['status'] ?? 'pending'}';
                              final total = (order['totalMinor'] as num?)?.toInt() ?? 0;
                              final currency = '${order['currency'] ?? 'LKR'}';
                              final busy = _updatingId == id;
                              return GlassCard(
                                child: ListTile(
                                  leading: const Icon(Icons.receipt_long, color: Color(0xFFFF6B00)),
                                  title: Text('Order #${_shortId(id)}'),
                                  subtitle: Text(
                                    'Status: ${_label(status)} • $currency ${(total / 100).toStringAsFixed(2)}',
                                  ),
                                  trailing: busy
                                      ? const SizedBox(
                                          width: 24,
                                          height: 24,
                                          child: CircularProgressIndicator(strokeWidth: 2),
                                        )
                                      : DropdownButton<String>(
                                          value: _statuses.contains(status) ? status : 'pending',
                                          items: _statuses
                                              .map((s) => DropdownMenuItem(
                                                    value: s,
                                                    child: Text(_label(s)),
                                                  ))
                                              .toList(),
                                          onChanged: (v) {
                                            if (v != null) _changeStatus(order, v);
                                          },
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
