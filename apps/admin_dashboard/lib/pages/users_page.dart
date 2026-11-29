import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uniqalbi_design_system/design_system.dart';

import '../services/admin_api.dart';
import '../services/admin_auth.dart';

class UsersPage extends ConsumerStatefulWidget {
  const UsersPage({super.key});

  @override
  ConsumerState<UsersPage> createState() => _UsersPageState();
}

class _UsersPageState extends ConsumerState<UsersPage> {
  static const _allRoles = <String>[
    'student',
    'university_admin',
    'operations_manager',
    'finance_manager',
    'content_moderator',
    'customer_support_agent',
    'platform_admin',
    'super_admin',
  ];

  final _search = TextEditingController();
  String _query = '';
  String? _busyId;

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<bool> _confirm({
    required String title,
    required String message,
    required String actionLabel,
  }) async {
    if (!mounted) return false;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: Text(message),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancel')),
          FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: Text(actionLabel)),
        ],
      ),
    );
    return confirmed == true;
  }

  Future<void> _update(DocumentSnapshot doc,
      {String? role, String? status}) async {
    if (_busyId != null) return;
    final payload = <String, dynamic>{};
    if (role != null) payload['role'] = role;
    if (status != null) payload['status'] = status;
    if (payload.isEmpty) return;

    final data = doc.data() as Map<String, dynamic>? ?? {};
    final name = '${data['displayName'] ?? data['email'] ?? doc.id}';

    setState(() => _busyId = doc.id);
    try {
      // All mutations go through the audited Worker endpoint.
      await ref
          .read(adminApiProvider)
          .patch('/admin/users/${doc.id}', data: payload);
      if (!mounted) return;
      final message = role != null
          ? 'Role updated to $role for $name'
          : 'User ${status == 'suspended' ? 'suspended' : 'activated'}: $name';
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(message)));
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
              content: Text('Could not update $name: ${_friendlyError(e)}')),
        );
      }
    } finally {
      if (mounted) setState(() => _busyId = null);
    }
  }

  Future<void> _changeRole(DocumentSnapshot doc, String nextRole) async {
    final data = doc.data() as Map<String, dynamic>? ?? {};
    final current = '${data['role'] ?? 'student'}';
    if (current == nextRole || _busyId != null) return;
    final name = '${data['displayName'] ?? data['email'] ?? doc.id}';
    final confirmed = await _confirm(
      title: 'Change role?',
      message:
          'Change $name\'s role from $current to $nextRole? This change is recorded in the audit log.',
      actionLabel: 'Change role',
    );
    if (confirmed) await _update(doc, role: nextRole);
  }

  Future<void> _toggleStatus(DocumentSnapshot doc) async {
    final data = doc.data() as Map<String, dynamic>? ?? {};
    final current = '${data['status'] ?? 'active'}';
    final suspended = current == 'suspended' || current == 'disabled';
    final next = suspended ? 'active' : 'suspended';
    if (_busyId != null) return;
    final name = '${data['displayName'] ?? data['email'] ?? doc.id}';
    if (!suspended) {
      final confirmed = await _confirm(
        title: 'Suspend $name?',
        message:
            'They will lose access until you activate them again. This change is recorded in the audit log.',
        actionLabel: 'Suspend user',
      );
      if (!confirmed) return;
    }
    await _update(doc, status: next);
  }

  @override
  Widget build(BuildContext context) {
    final sessionRole =
        ref.watch(adminAuthGateProvider.select((gate) => gate.session.role));
    final availableRoles = List<String>.from(_allRoles);
    if (sessionRole != 'super_admin') {
      // The Worker rejects privileged role assignment from non-super admins.
      availableRoles
          .removeWhere((r) => r == 'super_admin' || r == 'platform_admin');
    }

    return Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('Users',
              style: TextStyle(fontSize: 24, fontWeight: FontWeight.w700)),
          const SizedBox(height: 12),
          TextField(
            controller: _search,
            onChanged: (value) =>
                setState(() => _query = value.trim().toLowerCase()),
            decoration: const InputDecoration(
              labelText: 'Search users',
              prefixIcon: Icon(Icons.search),
              isDense: true,
            ),
          ),
          const SizedBox(height: 16),
          Expanded(
            child: StreamBuilder<QuerySnapshot>(
              stream: FirebaseFirestore.instance
                  .collection('users')
                  .limit(200)
                  .snapshots(),
              builder: (ctx, snap) {
                if (snap.connectionState == ConnectionState.waiting)
                  return const LoadingState();
                if (snap.hasError) {
                  return ErrorState(
                    message: 'Could not load users: ${snap.error}',
                    onRetry: () => setState(() {}),
                  );
                }
                final docs = snap.data?.docs ?? [];
                final visible = docs.where((doc) {
                  if (_query.isEmpty) return true;
                  final d = doc.data() as Map<String, dynamic>;
                  return '${d['displayName'] ?? ''} ${d['email'] ?? ''} ${d['role'] ?? ''} ${d['status'] ?? ''}'
                      .toLowerCase()
                      .contains(_query);
                }).toList()
                  ..sort((a, b) {
                    final ad = a.data() as Map<String, dynamic>;
                    final bd = b.data() as Map<String, dynamic>;
                    return '${ad['displayName'] ?? ad['email'] ?? ''}'
                        .toLowerCase()
                        .compareTo('${bd['displayName'] ?? bd['email'] ?? ''}'
                            .toLowerCase());
                  });
                if (visible.isEmpty) {
                  return EmptyState(
                    title: _query.isEmpty
                        ? 'No users'
                        : 'No users match "$_query"',
                    icon: Icons.people_outline,
                  );
                }
                return ListView.builder(
                  itemCount: visible.length,
                  itemBuilder: (_, i) {
                    final doc = visible[i];
                    final d = doc.data() as Map<String, dynamic>;
                    final role = '${d['role'] ?? 'student'}';
                    final status = '${d['status'] ?? 'active'}';
                    final suspended =
                        status == 'suspended' || status == 'disabled';
                    final busy = _busyId == doc.id;
                    final roles = List<String>.from(availableRoles);
                    if (!roles.contains(role)) roles.add(role);

                    return GlassCard(
                      child: ListTile(
                        leading:
                            const Icon(Icons.person, color: Color(0xFFFF6B00)),
                        title:
                            Text('${d['displayName'] ?? d['email'] ?? doc.id}'),
                        subtitle: Text(
                            '${d['email'] ?? ''} • Role: $role • Status: $status'),
                        trailing: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (busy)
                              const Padding(
                                padding: EdgeInsets.symmetric(horizontal: 8),
                                child: SizedBox(
                                  width: 18,
                                  height: 18,
                                  child:
                                      CircularProgressIndicator(strokeWidth: 2),
                                ),
                              )
                            else
                              IconButton(
                                tooltip: suspended
                                    ? 'Activate user'
                                    : 'Suspend user',
                                icon: Icon(suspended
                                    ? Icons.play_arrow
                                    : Icons.block_outlined),
                                onPressed: () => _toggleStatus(doc),
                              ),
                            DropdownButton<String>(
                              value: role,
                              isDense: true,
                              style: const TextStyle(fontSize: 12),
                              items: [
                                for (final r in roles)
                                  DropdownMenuItem<String>(
                                    value: r,
                                    child: Text(r.replaceAll('_', ' ')),
                                  ),
                              ],
                              onChanged: busy
                                  ? null
                                  : (value) {
                                      if (value != null)
                                        _changeRole(doc, value);
                                    },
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
