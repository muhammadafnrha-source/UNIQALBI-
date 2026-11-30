// Unified orders management. Reads and updates use the audited Worker order
// endpoints; the route stays /food/orders for backward compatibility.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uniqalbi_design_system/design_system.dart';

import '../services/admin_api.dart';
import '../services/admin_auth.dart';
import '../widgets/university_filter.dart';

class FoodOrdersPage extends ConsumerStatefulWidget {
  const FoodOrdersPage({super.key});

  @override
  ConsumerState<FoodOrdersPage> createState() => _FoodOrdersPageState();
}

class _FoodOrdersPageState extends ConsumerState<FoodOrdersPage> {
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
  static const services = <String>[
    'food',
    'transport',
    'accommodation',
    'healthcare',
    'jobs',
  ];

  String _serviceKey = 'all';
  String _statusFilter = 'all';
  String? _universityId;
  List<Map<String, dynamic>> _orders = const <Map<String, dynamic>>[];
  String? _error;
  bool _loading = true;
  String? _busyKey;

  @override
  void initState() {
    super.initState();
    _load();
  }

  String? get _effectiveUniversityId {
    final role = ref.read(adminAuthGateProvider).session.role;
    // Scoped roles (including orders_admin) can never browse another campus.
    return platformAdminRoles.contains(role)
        ? _universityId
        : ref.read(adminAuthGateProvider).session.universityId;
  }

  Future<void> _load({bool showLoading = true}) async {
    setState(() {
      if (showLoading) _loading = true;
      _error = null;
    });
    try {
      final orders = await ref.read(adminApiProvider).getOrders(
            serviceKey: _serviceKey == 'all' ? null : _serviceKey,
            universityId: _effectiveUniversityId,
            status: _statusFilter == 'all' ? null : _statusFilter,
          );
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
    final collection = '${order['collection'] ?? 'food_orders'}';
    final current = '${order['status'] ?? 'pending'}';
    if (id.isEmpty || next == current || _busyKey != null) return;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Change order status?'),
        content: Text('Change order #${shortId(id)} from ${label(current)} to ${label(next)}?'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Change')),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    setState(() => _busyKey = '$collection/$id');
    try {
      await ref.read(adminApiProvider).updateOrderStatus(collection, id, next);
      await _load(showLoading: false);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Order status set to ${label(next)}')),
      );
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Status update failed: ${describeError(e)}')),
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
      await ref.read(adminApiProvider).archiveOrder(collection, id);
      await _load(showLoading: false);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Archive failed: ${describeError(e)}')),
        );
      }
    } finally {
      if (mounted) setState(() => _busyKey = null);
    }
  }

  Future<void> _clearCompleted() async {
    if (_busyKey != null) return;
    final completed = _orders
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
      final api = ref.read(adminApiProvider);
      for (final order in completed) {
        await api.archiveOrder(
          '${order['collection'] ?? 'food_orders'}',
          '${order['id'] ?? ''}',
        );
      }
      await _load(showLoading: false);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Archive failed: ${describeError(e)}')),
        );
      }
    } finally {
      if (mounted) setState(() => _busyKey = null);
    }
  }

  static String label(String value) {
    if (value == 'all') return 'All statuses';
    final words = value.replaceAll('_', ' ');
    return words.isEmpty ? words : words[0].toUpperCase() + words.substring(1);
  }

  static String shortId(String id) => id.length > 8 ? '${id.substring(0, 8)}…' : id;

  @override
  Widget build(BuildContext context) {
    final session = ref.watch(adminAuthGateProvider.select((gate) => gate.session));
    final canFilterUniversity = platformAdminRoles.contains(session.role);
    final selectedTab = services.indexOf(_serviceKey);
    final groups = <String, List<Map<String, dynamic>>>{};
    for (final order in _orders) {
      final key = '${order['serviceKey'] ?? 'other'}';
      groups.putIfAbsent(key, () => <Map<String, dynamic>>[]).add(order);
    }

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
              const Text('Orders', style: TextStyle(fontSize: 24, fontWeight: FontWeight.w700)),
              OutlinedButton.icon(
                onPressed: _busyKey == null ? _clearCompleted : null,
                icon: const Icon(Icons.archive_outlined),
                label: const Text('Clear completed'),
              ),
              IconButton(tooltip: 'Refresh', onPressed: () => _load(), icon: const Icon(Icons.refresh)),
            ],
          ),
          const SizedBox(height: 12),
          DefaultTabController(
            length: services.length + 1,
            child: TabBar(
              isScrollable: true,
              onTap: (index) {
                final next = index == 0 ? 'all' : services[index - 1];
                if (next == _serviceKey) return;
                setState(() => _serviceKey = next);
                _load();
              },
              tabs: [
                const Tab(text: 'All'),
                for (final service in services) Tab(text: label(service)),
              ],
            ),
          ),
          const SizedBox(height: 12),
          LayoutBuilder(
            builder: (context, constraints) => Wrap(
              spacing: 12,
              runSpacing: 12,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                SizedBox(
                  width: 200,
                  child: DropdownButtonFormField<String>(
                    value: _statusFilter,
                    isDense: true,
                    isExpanded: true,
                    decoration: const InputDecoration(labelText: 'Status', isDense: true),
                    items: filters
                        .map((s) => DropdownMenuItem<String>(value: s, child: Text(label(s))))
                        .toList(),
                    onChanged: (value) {
                      if (value == null || value == _statusFilter) return;
                      setState(() => _statusFilter = value);
                      _load();
                    },
                  ),
                ),
                if (canFilterUniversity)
                  SizedBox(
                    width: constraints.maxWidth < 720 ? double.maxFinite : 240,
                    child: UniversityFilter(
                      value: _universityId,
                      onChanged: (value) {
                        setState(() => _universityId = value);
                        _load();
                      },
                    ),
                  )
                else
                  Chip(
                    avatar: const Icon(Icons.school_outlined, size: 18),
                    label: Text('University: ${session.universityId ?? 'Not assigned'}'),
                  ),
                Text(
                  selectedTab < 0 ? 'All services' : label(services[selectedTab]),
                  style: const TextStyle(color: Colors.grey),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          Expanded(
            child: _loading
                ? const LoadingState()
                : _error != null
                    ? ErrorState(message: 'Could not load orders: $_error', onRetry: _load)
                    : _orders.isEmpty
                        ? EmptyState(
                            title: 'No orders',
                            subtitle: 'No orders match the current filters.',
                            icon: Icons.receipt_long_outlined,
                          )
                        : ListView(
                            children: [
                              for (final entry in groups.entries) ...[
                                if (_serviceKey == 'all')
                                  Padding(
                                    padding: const EdgeInsets.symmetric(vertical: 8),
                                    child: Text(
                                      label(entry.key),
                                      style: const TextStyle(
                                        fontSize: 16,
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
          '${label('${order['serviceKey'] ?? ''}')} • ${label(status)} • '
          '${order['universityId'] ?? 'No university'} • '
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
