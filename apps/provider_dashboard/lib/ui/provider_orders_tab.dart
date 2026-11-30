// Provider-facing unified orders queue. All reads and mutations go through the
// audited Worker endpoints; university/provider scope is enforced server-side.
import 'package:flutter/material.dart';
import 'package:uniqalbi_design_system/design_system.dart';

import '../api/worker_api_client.dart';
import '../domain/provider_policy.dart';

class ProviderOrdersTab extends StatefulWidget {
  const ProviderOrdersTab({
    super.key,
    required this.api,
    required this.categories,
  });

  final WorkerApiClient api;
  final List<ProviderCategory> categories;

  @override
  State<ProviderOrdersTab> createState() => _ProviderOrdersTabState();
}

class _ProviderOrdersTabState extends State<ProviderOrdersTab> {
  static const statuses = <String>[
    'pending',
    'confirmed',
    'preparing',
    'ready_for_collection',
    'completed',
    'cancelled',
    'rejected',
  ];
  static const filters = <String>['all', ...statuses];

  String _serviceKey = 'all';
  String _status = 'all';
  List<Map<String, dynamic>> _orders = const <Map<String, dynamic>>[];
  bool _loading = true;
  String? _error;
  String? _busyKey;

  /// Only the provider's assigned categories. No fallback service keys: an
  /// unassigned provider must never see another category's orders.
  List<String> get _services {
    final keys = <String>[];
    final seen = <String>{};
    for (final category in widget.categories) {
      final key = canonicalServiceKey(category.key);
      if (key.isNotEmpty && seen.add(key)) keys.add(key);
    }
    return keys;
  }

  String get _effectiveServiceKey {
    final key = _serviceKey;
    if (key == 'all' || _services.contains(key)) return key;
    return 'all';
  }

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(covariant ProviderOrdersTab oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_effectiveServiceKey != _serviceKey) {
      setState(() => _serviceKey = 'all');
      _load();
    }
  }

  Future<void> _load({bool showLoading = true}) async {
    setState(() {
      if (showLoading) _loading = true;
      _error = null;
    });
    try {
      final serviceKey = _effectiveServiceKey;
      final orders = await widget.api.getProviderOrders(
        serviceKey: serviceKey == 'all' ? null : serviceKey,
        status: _status == 'all' ? null : _status,
      );
      if (!mounted) return;
      setState(() {
        _orders = orders;
        _loading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _error = '$error';
        _loading = false;
      });
    }
  }

  Future<void> _changeStatus(Map<String, dynamic> order, String next) async {
    final id = '${order['id'] ?? ''}';
    final collection = '${order['collection'] ?? 'food_orders'}';
    if (id.isEmpty || next == '${order['status'] ?? ''}' || _busyKey != null) return;
    setState(() => _busyKey = '$collection/$id');
    try {
      await widget.api.updateOrderStatus(collection, id, next);
      await _load(showLoading: false);
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Status update failed: $error')),
        );
      }
    } finally {
      if (mounted) setState(() => _busyKey = null);
    }
  }

  Future<void> _archive(Map<String, dynamic> order) async {
    final id = '${order['id'] ?? ''}';
    final collection = '${order['collection'] ?? 'food_orders'}';
    if (id.isEmpty || _busyKey != null) return;
    setState(() => _busyKey = '$collection/$id');
    try {
      await widget.api.archiveOrder(collection, id);
      await _load(showLoading: false);
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Archive failed: $error')),
        );
      }
    } finally {
      if (mounted) setState(() => _busyKey = null);
    }
  }

  Future<void> _clearCompleted() async {
    if (_busyKey != null) return;
    final allowed = _services.toSet();
    final completed = _orders
        .where((order) => allowed.contains(canonicalServiceKey('${order['serviceKey'] ?? ''}')))
        .where((order) => '${order['status'] ?? ''}' == 'completed')
        .toList();
    if (completed.isEmpty) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Clear completed orders?'),
        content: Text('Archive ${completed.length} completed order(s)?'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Archive')),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() => _busyKey = 'bulk');
    try {
      for (final order in completed) {
        await widget.api.archiveOrder(
          '${order['collection'] ?? 'food_orders'}',
          '${order['id'] ?? ''}',
        );
      }
      await _load(showLoading: false);
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Archive failed: $error')),
        );
      }
    } finally {
      if (mounted) setState(() => _busyKey = null);
    }
  }

  static String label(String value) {
    if (value == 'all') return 'All';
    final words = value.replaceAll('_', ' ');
    return words.isEmpty ? words : words[0].toUpperCase() + words.substring(1);
  }

  static String shortId(String id) => id.length > 8 ? '${id.substring(0, 8)}…' : id;

  @override
  Widget build(BuildContext context) {
    final services = _services;
    if (services.isEmpty) {
      return const EmptyState(
        title: 'No assigned services',
        subtitle: 'Ask an administrator to assign a service category to your provider account.',
        icon: Icons.category_outlined,
      );
    }
    final selected = _effectiveServiceKey;
    final selectedTab = services.indexOf(selected);
    final allowed = services.toSet();
    final groups = <String, List<Map<String, dynamic>>>{};
    for (final order in _orders) {
      final key = canonicalServiceKey('${order['serviceKey'] ?? 'other'}');
      if (!allowed.contains(key)) continue;
      groups.putIfAbsent(key, () => <Map<String, dynamic>>[]).add(order);
    }
    final visibleOrders = groups.values.expand((orders) => orders).toList();
    return DefaultTabController(
      length: services.length + 1,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 20, 20, 0),
            child: Row(
              children: [
                Text('Orders', style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w700)),
                const Spacer(),
                OutlinedButton.icon(
                  onPressed: _busyKey == null ? _clearCompleted : null,
                  icon: const Icon(Icons.archive_outlined),
                  label: const Text('Clear completed'),
                ),
              ],
            ),
          ),
          TabBar(
            isScrollable: true,
            onTap: (index) {
              final next = index == 0 ? 'all' : services[index - 1];
              if (next == selected) return;
              setState(() => _serviceKey = next);
              _load();
            },
            tabs: [
              const Tab(text: 'All'),
              for (final service in services) Tab(text: humanizeServiceKey(service)),
            ],
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 4),
            child: Row(
              children: [
                SizedBox(
                  width: 220,
                  child: DropdownButtonFormField<String>(
                    value: _status,
                    isDense: true,
                    isExpanded: true,
                    decoration: const InputDecoration(labelText: 'Status', isDense: true),
                    items: filters
                        .map((s) => DropdownMenuItem<String>(value: s, child: Text(label(s))))
                        .toList(),
                    onChanged: (value) {
                      if (value == null || value == _status) return;
                      setState(() => _status = value);
                      _load();
                    },
                  ),
                ),
                const SizedBox(width: 12),
                IconButton(
                  tooltip: 'Refresh',
                  onPressed: () => _load(),
                  icon: const Icon(Icons.refresh),
                ),
                const Spacer(),
                Text(
                  selectedTab < 0
                      ? 'All services'
                      : humanizeServiceKey(services[selectedTab]),
                  style: const TextStyle(color: Colors.grey),
                ),
              ],
            ),
          ),
          Expanded(
            child: _loading
                ? const LoadingState()
                : _error != null
                    ? ErrorState(message: 'Could not load orders: $_error', onRetry: _load)
                    : visibleOrders.isEmpty
                        ? const EmptyState(
                            title: 'No orders',
                            subtitle: 'No orders match the current filters.',
                            icon: Icons.receipt_long_outlined,
                          )
                        : ListView(
                            padding: const EdgeInsets.fromLTRB(20, 8, 20, 20),
                            children: [
                              for (final entry in groups.entries) ...[
                                Padding(
                                  padding: const EdgeInsets.symmetric(vertical: 8),
                                  child: Text(
                                    humanizeServiceKey(entry.key),
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w700,
                                      color: Color(0xFFFF6B00),
                                    ),
                                  ),
                                ),
                                for (final order in entry.value)
                                  Padding(
                                    padding: const EdgeInsets.only(bottom: 8),
                                    child: _orderCard(context, order),
                                  ),
                              ],
                            ],
                          ),
          ),
        ],
      ),
    );
  }

  Widget _orderCard(BuildContext context, Map<String, dynamic> order) {
    final id = '${order['id'] ?? ''}';
    final collection = '${order['collection'] ?? 'food_orders'}';
    final status = '${order['status'] ?? 'pending'}';
    final total = (order['totalMinor'] as num?)?.toInt() ?? 0;
    final currency = '${order['currency'] ?? 'LKR'}';
    final busy = _busyKey == '$collection/$id';
    return GlassCard(
      child: ListTile(
        leading: const Icon(Icons.receipt_long, color: Color(0xFFFF6B00)),
        title: Text('Order #${shortId(id)}'),
        subtitle: Text(
          '${humanizeServiceKey('${order['serviceKey'] ?? ''}')} • '
          '${label(status)} • ${order['universityId'] ?? 'No university'} • '
          '${order['providerId'] ?? order['vendorId'] ?? 'No provider'} • '
          '${order['itemCount'] ?? 0} item(s) • '
          '$currency ${(total / 100).toStringAsFixed(2)}',
        ),
        trailing: busy
            ? const SizedBox(
                width: 24,
                height: 24,
                child: CircularProgressIndicator(strokeWidth: 2),
              )
            : Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  DropdownButton<String>(
                    value: statuses.contains(status) ? status : 'pending',
                    items: statuses
                        .map((s) => DropdownMenuItem<String>(value: s, child: Text(label(s))))
                        .toList(),
                    onChanged: (value) {
                      if (value != null) _changeStatus(order, value);
                    },
                  ),
                  if (status == 'completed')
                    IconButton(
                      tooltip: 'Archive completed order',
                      icon: const Icon(Icons.archive_outlined),
                      onPressed: () => _archive(order),
                    ),
                ],
              ),
      ),
    );
  }
}
