// Role and permission management. Privileged roles can only be assigned by a
// super admin; the Worker repeats this guard for every mutation.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uniqalbi_design_system/design_system.dart';

import '../services/admin_api.dart';
import '../services/admin_auth.dart';
import '../utils/admin_page_logic.dart';

const _permissionKeys = <String>[
  'view',
  'create',
  'edit',
  'approve',
  'reject',
  'suspend',
  'delete',
  'export',
  'finance',
  'moderation',
  'config',
  'userManagement',
  'universityManagement',
];

class RolesPage extends ConsumerStatefulWidget {
  const RolesPage({super.key});

  @override
  ConsumerState<RolesPage> createState() => _RolesPageState();
}

class _RolesPageState extends ConsumerState<RolesPage> {
  List<Map<String, dynamic>> _users = const [];
  bool _loading = true;
  String? _error;
  String? _busyId;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final users = await ref.read(adminApiProvider).listRoles();
      if (!mounted) return;
      setState(() {
        _users = users;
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

  Map<String, bool> _permissionsOf(Map<String, dynamic> user) {
    final raw = user['permissions'];
    if (raw is Map) {
      return <String, bool>{
        for (final key in _permissionKeys) key: raw[key] == true || raw[key] == 'true',
      };
    }
    if (raw is List) {
      final granted = raw.whereType<String>().toSet();
      return <String, bool>{
        for (final key in _permissionKeys) key: granted.contains(key),
      };
    }
    return <String, bool>{
      for (final key in _permissionKeys) key: false,
    };
  }

  Future<void> _edit(Map<String, dynamic> user, String? actorRole) async {
    final uid = '${user['uid'] ?? user['id'] ?? ''}';
    if (uid.isEmpty || _busyId != null) return;
    final name = '${user['displayName'] ?? user['email'] ?? uid}';
    String role = '${user['role'] ?? roleStudent}';
    final permissions = _permissionsOf(user);
    bool saving = false;
    String? dialogError;
    final formKey = GlobalKey<FormState>();
    final roles = allUserRoles.toList()..sort();

    final saved = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) => StatefulBuilder(
        builder: (dialogContext, setDialogState) => AlertDialog(
          title: Text('Roles for $name'),
          content: SizedBox(
            width: 520,
            child: SingleChildScrollView(
              child: Form(
                key: formKey,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    DropdownButtonFormField<String>(
                      value: roles.contains(role) ? role : roles.first,
                      decoration: const InputDecoration(labelText: 'Role'),
                      items: roles
                          .map(
                            (candidate) => DropdownMenuItem<String>(
                              value: candidate,
                              enabled: canAssignRole(actorRole, candidate),
                              child: Text(
                                labelFor(candidate),
                                style: TextStyle(
                                  color: canAssignRole(actorRole, candidate)
                                      ? null
                                      : Theme.of(context).disabledColor,
                                ),
                              ),
                            ),
                          )
                          .toList(),
                      onChanged: saving
                          ? null
                          : (value) {
                              if (value == null || !canAssignRole(actorRole, value)) return;
                              setDialogState(() => role = value);
                            },
                    ),
                    const SizedBox(height: 8),
                    if (!canAssignRole(actorRole, role))
                      const Text(
                        'Only a super admin can assign privileged roles.',
                        style: TextStyle(fontSize: 12, color: Colors.deepOrange),
                      ),
                    const SizedBox(height: 12),
                    Text('Permissions', style: Theme.of(context).textTheme.titleMedium),
                    ..._permissionKeys.map(
                      (key) => SwitchListTile(
                        dense: true,
                        title: Text(labelFor(key)),
                        value: permissions[key] ?? false,
                        onChanged: saving || !canAssignRole(actorRole, role)
                            ? null
                            : (value) => setDialogState(() => permissions[key] = value),
                      ),
                    ),
                    if (dialogError != null) ...[
                      const SizedBox(height: 8),
                      Text(dialogError!,
                          style: TextStyle(color: Theme.of(context).colorScheme.error)),
                    ],
                  ],
                ),
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: saving ? null : () => Navigator.pop(dialogContext, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: saving || !canAssignRole(actorRole, role)
                  ? null
                  : () async {
                      if (!formKey.currentState!.validate()) return;
                      setDialogState(() => saving = true);
                      try {
                        await ref.read(adminApiProvider).updateRole(
                              userId: uid,
                              role: role,
                              permissions: permissions,
                            );
                        if (dialogContext.mounted) Navigator.pop(dialogContext, true);
                      } catch (e) {
                        if (dialogContext.mounted) {
                          setDialogState(() {
                            saving = false;
                            dialogError = 'Could not save roles: ${describeError(e)}';
                          });
                        }
                      }
                    },
              child: Text(saving ? 'Saving...' : 'Save'),
            ),
          ],
        ),
      ),
    );
    if (saved == true) await _load();
  }

  @override
  Widget build(BuildContext context) {
    final actorRole = ref.watch(adminAuthGateProvider.select((gate) => gate.session.role));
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
              const Text('Roles & Permissions',
                  style: TextStyle(fontSize: 24, fontWeight: FontWeight.w700)),
              if (actorRole != roleSuperAdmin)
                const Text(
                  'View only: privileged roles require a super admin.',
                  style: TextStyle(fontSize: 12, color: Colors.deepOrange),
                ),
              IconButton(tooltip: 'Refresh', onPressed: _load, icon: const Icon(Icons.refresh)),
            ],
          ),
          const SizedBox(height: 16),
          Expanded(
            child: _loading
                ? const LoadingState()
                : _error != null
                    ? ErrorState(message: 'Could not load roles: $_error', onRetry: _load)
                    : _users.isEmpty
                        ? const EmptyState(
                            title: 'No users found',
                            subtitle: 'Roles appear here once users are registered.',
                            icon: Icons.admin_panel_settings_outlined,
                          )
                        : ListView.separated(
                            itemCount: _users.length,
                            separatorBuilder: (_, __) => const SizedBox(height: 8),
                            itemBuilder: (_, i) {
                              final user = _users[i];
                              final uid = '${user['uid'] ?? user['id'] ?? ''}';
                              final role = '${user['role'] ?? roleStudent}';
                              final granted = _permissionsOf(user).entries
                                  .where((entry) => entry.value)
                                  .map((entry) => entry.key)
                                  .toList();
                              return GlassCard(
                                child: ListTile(
                                  leading: const Icon(Icons.person_outline,
                                      color: Color(0xFFFF6B00)),
                                  title: Text(
                                      '${user['displayName'] ?? user['email'] ?? uid}'),
                                  subtitle: Text(
                                    '$role • ${granted.isEmpty ? 'no explicit permissions' : granted.join(', ')}',
                                  ),
                                  trailing: TextButton(
                                    onPressed: _busyId == uid
                                        ? null
                                        : () => _edit(user, actorRole),
                                    child: const Text('Edit'),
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
