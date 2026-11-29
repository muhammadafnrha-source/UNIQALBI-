// Remote service catalog configuration (public read, audited Worker writes).
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uniqalbi_design_system/design_system.dart';

import '../services/admin_api.dart';

class ServicesPage extends ConsumerStatefulWidget {
  const ServicesPage({super.key});

  @override
  ConsumerState<ServicesPage> createState() => _ServicesPageState();
}

class _ServicesPageState extends ConsumerState<ServicesPage> {
  final _search = TextEditingController();
  String _query = '';
  String? _busyId;

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> _edit(DocumentSnapshot? doc) async {
    final data = doc?.data() as Map<String, dynamic>? ?? {};
    final key = TextEditingController(text: '${data['key'] ?? ''}');
    final name = TextEditingController(text: '${data['name'] ?? ''}');
    final description =
        TextEditingController(text: '${data['description'] ?? ''}');
    final icon = TextEditingController(text: '${data['icon'] ?? ''}');
    final order = TextEditingController(text: '${data['order'] ?? 0}');
    String status = '${data['status'] ?? 'active'}';
    final formKey = GlobalKey<FormState>();
    bool saving = false;

    final saved = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: Text(doc == null ? 'Add service' : 'Edit service'),
          content: Form(
            key: formKey,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextFormField(
                    controller: key,
                    enabled: !saving,
                    decoration: const InputDecoration(labelText: 'Key'),
                    validator: (v) =>
                        (v == null || v.trim().isEmpty) ? 'Required' : null,
                  ),
                  TextFormField(
                    controller: name,
                    enabled: !saving,
                    decoration: const InputDecoration(labelText: 'Name'),
                    validator: (v) =>
                        (v == null || v.trim().isEmpty) ? 'Required' : null,
                  ),
                  TextFormField(
                    controller: description,
                    enabled: !saving,
                    decoration: const InputDecoration(labelText: 'Description'),
                  ),
                  TextFormField(
                    controller: icon,
                    enabled: !saving,
                    decoration: const InputDecoration(labelText: 'Icon name'),
                  ),
                  TextFormField(
                    controller: order,
                    enabled: !saving,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(labelText: 'Order'),
                    validator: (v) => (v != null &&
                            v.trim().isNotEmpty &&
                            int.tryParse(v.trim()) == null)
                        ? 'Enter a whole number'
                        : null,
                  ),
                  DropdownButtonFormField<String>(
                    value: status,
                    items: const ['active', 'inactive']
                        .map((s) => DropdownMenuItem(value: s, child: Text(s)))
                        .toList(),
                    onChanged: saving
                        ? null
                        : (value) =>
                            setDialogState(() => status = value ?? 'active'),
                    decoration: const InputDecoration(labelText: 'Status'),
                  ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: saving ? null : () => Navigator.pop(ctx, false),
              child: const Text('Cancel'),
            ),
            ElevatedButton(
              onPressed: saving
                  ? null
                  : () async {
                      if (!formKey.currentState!.validate()) return;
                      setDialogState(() => saving = true);
                      final payload = <String, dynamic>{
                        'key': key.text.trim(),
                        'name': name.text.trim(),
                        'description': description.text.trim(),
                        'icon': icon.text.trim(),
                        'order': int.tryParse(order.text.trim()) ?? 0,
                        'status': status,
                      };
                      try {
                        if (doc == null) {
                          await ref
                              .read(adminApiProvider)
                              .post('/admin/services', data: payload);
                        } else {
                          await ref.read(adminApiProvider).patch(
                              '/admin/services/${doc.id}',
                              data: payload);
                        }
                        if (ctx.mounted) Navigator.pop(ctx, true);
                      } catch (e) {
                        if (ctx.mounted) {
                          setDialogState(() => saving = false);
                          ScaffoldMessenger.of(ctx).showSnackBar(
                            SnackBar(
                                content: Text(
                                    'Could not save service: ${_friendlyError(e)}')),
                          );
                        }
                      }
                    },
              child: Text(saving ? 'Saving...' : 'Save'),
            ),
          ],
        ),
      ),
    );
    key.dispose();
    name.dispose();
    description.dispose();
    icon.dispose();
    order.dispose();
    if (saved == true && mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('Service saved')));
    }
  }

  Future<void> _toggleStatus(DocumentSnapshot doc) async {
    if (_busyId != null) return;
    final data = doc.data() as Map<String, dynamic>? ?? {};
    final next =
        '${data['status'] ?? 'active'}' == 'active' ? 'inactive' : 'active';
    final label = '${data['name'] ?? doc.id}';

    setState(() => _busyId = doc.id);
    try {
      await ref
          .read(adminApiProvider)
          .patch('/admin/services/${doc.id}', data: {'status': next});
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('$label set to $next')),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
              content: Text('Could not update $label: ${_friendlyError(e)}')),
        );
      }
    } finally {
      if (mounted) setState(() => _busyId = null);
    }
  }

  Future<void> _delete(DocumentSnapshot doc) async {
    final data = doc.data() as Map<String, dynamic>? ?? {};
    final label = '${data['name'] ?? doc.id}';
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Delete $label?'),
        content: const Text(
            'This cannot be undone. The deletion is recorded in the audit log.'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancel')),
          FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Delete')),
        ],
      ),
    );
    if (confirmed != true || _busyId != null || !mounted) return;

    setState(() => _busyId = doc.id);
    try {
      await ref.read(adminApiProvider).delete('/admin/services/${doc.id}');
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('$label deleted')));
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
              content: Text('Could not delete $label: ${_friendlyError(e)}')),
        );
      }
    } finally {
      if (mounted) setState(() => _busyId = null);
    }
  }

  int _orderOf(Map<String, dynamic> data) {
    final value = data['order'];
    if (value is num) return value.toInt();
    return int.tryParse('$value') ?? 0;
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(children: [
            const Text('Service Management',
                style: TextStyle(fontSize: 24, fontWeight: FontWeight.w700)),
            const Spacer(),
            ElevatedButton.icon(
              onPressed: _busyId == null ? () => _edit(null) : null,
              icon: const Icon(Icons.add),
              label: const Text('Add service'),
            ),
          ]),
          const SizedBox(height: 12),
          TextField(
            controller: _search,
            onChanged: (value) =>
                setState(() => _query = value.trim().toLowerCase()),
            enabled: _busyId == null,
            decoration: const InputDecoration(
              labelText: 'Search services',
              prefixIcon: Icon(Icons.search),
              isDense: true,
            ),
          ),
          const SizedBox(height: 16),
          Expanded(
            child: StreamBuilder<QuerySnapshot>(
              stream: FirebaseFirestore.instance
                  .collection('service_categories')
                  .snapshots(),
              builder: (ctx, snap) {
                if (snap.connectionState == ConnectionState.waiting)
                  return const LoadingState();
                if (snap.hasError) {
                  return ErrorState(
                    message: 'Could not load services: ${snap.error}',
                    onRetry: () => setState(() {}),
                  );
                }
                final docs = snap.data?.docs ?? [];
                final visible = docs.where((doc) {
                  if (_query.isEmpty) return true;
                  final d = doc.data() as Map<String, dynamic>;
                  return '${d['key'] ?? ''} ${d['name'] ?? ''} ${d['status'] ?? ''}'
                      .toLowerCase()
                      .contains(_query);
                }).toList()
                  ..sort((a, b) {
                    final ad = a.data() as Map<String, dynamic>;
                    final bd = b.data() as Map<String, dynamic>;
                    final byOrder = _orderOf(ad).compareTo(_orderOf(bd));
                    if (byOrder != 0) return byOrder;
                    return '${ad['name'] ?? ''}'
                        .toLowerCase()
                        .compareTo('${bd['name'] ?? ''}'.toLowerCase());
                  });
                if (visible.isEmpty) {
                  return EmptyState(
                    title: _query.isEmpty
                        ? 'No service categories'
                        : 'No matches for "$_query"',
                    icon: Icons.apps_outlined,
                  );
                }
                return ListView.builder(
                  itemCount: visible.length,
                  itemBuilder: (_, i) {
                    final doc = visible[i];
                    final d = doc.data() as Map<String, dynamic>;
                    final active = '${d['status'] ?? 'active'}' == 'active';
                    final busy = _busyId == doc.id;
                    return GlassCard(
                      child: ListTile(
                        leading:
                            const Icon(Icons.apps, color: Color(0xFFFF6B00)),
                        title: Text('${d['name'] ?? doc.id}'),
                        subtitle: Text(
                            '${d['key'] ?? ''} • ${d['status'] ?? ''} • Order: ${_orderOf(d)}'),
                        trailing: busy
                            ? const Padding(
                                padding: EdgeInsets.symmetric(horizontal: 8),
                                child: SizedBox(
                                  width: 18,
                                  height: 18,
                                  child:
                                      CircularProgressIndicator(strokeWidth: 2),
                                ),
                              )
                            : Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  IconButton(
                                    tooltip: active ? 'Deactivate' : 'Activate',
                                    icon: Icon(active
                                        ? Icons.toggle_on
                                        : Icons.toggle_off),
                                    onPressed: () => _toggleStatus(doc),
                                  ),
                                  IconButton(
                                    tooltip: 'Edit',
                                    icon: const Icon(Icons.edit_outlined),
                                    onPressed: () => _edit(doc),
                                  ),
                                  IconButton(
                                    tooltip: 'Delete',
                                    icon: const Icon(Icons.delete_outline),
                                    onPressed: () => _delete(doc),
                                  ),
                                ],
                              ),
                      ),
                    );
                  },
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

String _friendlyError(Object error) {
  if (error is DioException) {
    if (error.response?.statusCode == 401)
      return 'Your session has expired. Please sign in again.';
    if (error.response?.statusCode == 403)
      return 'You do not have permission to make this change.';
  }
  final message = describeError(error);
  final lower = message.toLowerCase();
  if (lower.contains('forbidden') || lower.contains('permission denied')) {
    return 'You do not have permission to make this change.';
  }
  return message.isEmpty ? 'Something went wrong. Please try again.' : message;
}
