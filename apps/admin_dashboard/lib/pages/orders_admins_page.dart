// Orders Admin account administration. The Worker owns Auth account creation,
// status changes and password resets; passwords are shown only once and never
// persisted in a submitted document.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uniqalbi_design_system/design_system.dart';

import '../services/admin_api.dart';
import '../utils/admin_page_logic.dart';
import '../widgets/university_filter.dart';

class OrdersAdminsPage extends ConsumerStatefulWidget {
  const OrdersAdminsPage({super.key, this.testUniversities});

  final List<Map<String, dynamic>>? testUniversities;

  @override
  ConsumerState<OrdersAdminsPage> createState() => _OrdersAdminsPageState();
}

class _OrdersAdminsPageState extends ConsumerState<OrdersAdminsPage> {
  String? _universityId;
  String? _statusFilter;
  String _query = '';
  final _search = TextEditingController();
  List<Map<String, dynamic>> _admins = const <Map<String, dynamic>>[];
  bool _loading = true;
  String? _error;
  String? _busyId;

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

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final items = await ref.read(adminApiProvider).listOrdersAdmins(
            universityId: _universityId,
            status: _statusFilter,
          );
      if (!mounted) return;
      setState(() {
        _admins = items;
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

  Future<void> _showOneTimePassword(String password) async {
    if (!mounted || password.isEmpty) return;
    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        title: const Text('Orders Admin created'),
        content: const Text(
          'Copy this temporary password now. It will not be shown again.',
        ),
        actions: [
          SelectableText(password, style: const TextStyle(fontFamily: 'monospace')),
          FilledButton(onPressed: () => Navigator.pop(ctx), child: const Text('Done')),
        ],
      ),
    );
  }

  Future<void> _create() async {
    final result = await showDialog<_CreateResult>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _CreateOrdersAdminDialog(testUniversities: widget.testUniversities),
    );
    if (result == null || !result.created || !mounted) return;
    if (result.password == null || result.password!.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Orders Admin created but no one-time password was returned. Reset the password to get a new one.',
          ),
        ),
      );
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Orders Admin created')),
      );
      await _showOneTimePassword(result.password!);
    }
    await _load();
  }

  Future<void> _setStatus(Map<String, dynamic> admin, String status) async {
    final uid = '${admin['uid'] ?? admin['id'] ?? ''}';
    if (uid.isEmpty || _busyId != null) return;
    setState(() => _busyId = uid);
    try {
      await ref.read(adminApiProvider).setOrdersAdminStatus(uid, status);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Orders Admin $status')),
        );
      }
      await _load();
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

  Future<void> _resetPassword(Map<String, dynamic> admin) async {
    final uid = '${admin['uid'] ?? admin['id'] ?? ''}';
    if (uid.isEmpty || _busyId != null) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Reset password?'),
        content: const Text('The Worker will generate a new one-time password.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Reset')),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() => _busyId = uid);
    try {
      final response = await ref.read(adminApiProvider).resetOrdersAdminPassword(uid);
      await _showOneTimePassword('${response['temporaryPassword'] ?? ''}');
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Reset failed: ${describeError(e)}')),
        );
      }
    } finally {
      if (mounted) setState(() => _busyId = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final visible = filterAdminDocuments(
      documents: _admins,
      query: _query,
      universityId: _universityId,
      status: _statusFilter,
      searchKeys: const ['displayName', 'email', 'uid', 'id', 'status'],
    );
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
              const Text('Orders Admins',
                  style: TextStyle(fontSize: 24, fontWeight: FontWeight.w700)),
              ElevatedButton.icon(
                onPressed: _busyId == null ? _create : null,
                icon: const Icon(Icons.person_add_alt_1),
                label: const Text('Create Orders Admin'),
              ),
              IconButton(tooltip: 'Refresh', onPressed: _load, icon: const Icon(Icons.refresh)),
            ],
          ),
          const SizedBox(height: 12),
          LayoutBuilder(
            builder: (context, constraints) => Wrap(
              spacing: 12,
              runSpacing: 12,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                SizedBox(
                  width: constraints.maxWidth < 720 ? double.maxFinite : 280,
                  child: TextField(
                    controller: _search,
                    onChanged: (value) => setState(() => _query = value.trim()),
                    decoration: const InputDecoration(
                      labelText: 'Search orders admins',
                      prefixIcon: Icon(Icons.search),
                      isDense: true,
                    ),
                  ),
                ),
                SizedBox(
                  width: constraints.maxWidth < 720 ? double.maxFinite : 220,
                  child: UniversityFilter(
                    value: _universityId,
                    testUniversities: widget.testUniversities,
                    onChanged: (value) {
                      setState(() => _universityId = value);
                      _load();
                    },
                  ),
                ),
                SizedBox(
                  width: 160,
                  child: DropdownButtonFormField<String?>(
                    value: _statusFilter,
                    isDense: true,
                    isExpanded: true,
                    decoration: const InputDecoration(labelText: 'Status', isDense: true),
                    items: const [
                      DropdownMenuItem<String?>(value: null, child: Text('All')),
                      DropdownMenuItem<String?>(value: 'active', child: Text('Active')),
                      DropdownMenuItem<String?>(value: 'pending', child: Text('Pending')),
                      DropdownMenuItem<String?>(value: 'suspended', child: Text('Suspended')),
                      DropdownMenuItem<String?>(value: 'disabled', child: Text('Disabled')),
                    ],
                    onChanged: (value) {
                      setState(() => _statusFilter = value);
                      _load();
                    },
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          Expanded(
            child: _loading
                ? const LoadingState()
                : _error != null
                    ? ErrorState(message: 'Could not load orders admins: $_error', onRetry: _load)
                    : visible.isEmpty
                        ? EmptyState(
                            title: _admins.isEmpty ? 'No Orders Admins yet' : 'No matches',
                            subtitle: 'Create an Orders Admin and assign a university.',
                            icon: Icons.people_alt_outlined,
                          )
                        : ListView.separated(
                            itemCount: visible.length,
                            separatorBuilder: (_, __) => const SizedBox(height: 8),
                            itemBuilder: (_, i) {
                              final admin = visible[i];
                              final uid = '${admin['uid'] ?? admin['id'] ?? ''}';
                              final displayName = '${admin['displayName'] ?? ''}';
                              final busy = _busyId == uid;
                              return GlassCard(
                                child: ListTile(
                                  leading: const Icon(Icons.admin_panel_settings_outlined,
                                      color: Color(0xFFFF6B00)),
                                  title: Text(displayName.isEmpty
                                      ? '${admin['email'] ?? uid}'
                                      : displayName),
                                  subtitle: Text(
                                    '${admin['email'] ?? ''} • ${admin['universityId'] ?? 'No university'} • '
                                    '${admin['status'] ?? 'pending'} • orders_admin',
                                  ),
                                  trailing: busy
                                      ? const SizedBox(
                                          width: 20,
                                          height: 20,
                                          child: CircularProgressIndicator(strokeWidth: 2),
                                        )
                                      : Wrap(
                                          spacing: 4,
                                          children: [
                                            DropdownButton<String>(
                                              value: const <String>[
                                                'pending', 'active', 'suspended', 'disabled',
                                              ].contains('${admin['status']}')
                                                  ? '${admin['status']}'
                                                  : 'pending',
                                              items: const ['pending', 'active', 'suspended', 'disabled']
                                                  .map((s) => DropdownMenuItem<String>(
                                                        value: s,
                                                        child: Text(s),
                                                      ))
                                                  .toList(),
                                              onChanged: (value) {
                                                if (value != null) _setStatus(admin, value);
                                              },
                                            ),
                                            IconButton(
                                              tooltip: 'Reset password',
                                              icon: const Icon(Icons.key_outlined),
                                              onPressed: () => _resetPassword(admin),
                                            ),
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

class _CreateResult {
  const _CreateResult({required this.created, this.password});

  final bool created;
  final String? password;
}

class _CreateOrdersAdminDialog extends ConsumerStatefulWidget {
  const _CreateOrdersAdminDialog({this.testUniversities});

  final List<Map<String, dynamic>>? testUniversities;

  @override
  ConsumerState<_CreateOrdersAdminDialog> createState() => _CreateOrdersAdminDialogState();
}

class _CreateOrdersAdminDialogState extends ConsumerState<_CreateOrdersAdminDialog> {
  final _email = TextEditingController();
  final _displayName = TextEditingController();
  final _phone = TextEditingController();
  final _password = TextEditingController();
  final _formKey = GlobalKey<FormState>();
  String? _universityId;
  bool _saving = false;
  String? _dialogError;

  @override
  void dispose() {
    _email.dispose();
    _displayName.dispose();
    _phone.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) return;
    if (_universityId == null || _universityId!.isEmpty) {
      setState(() => _dialogError = 'Select a university');
      return;
    }
    setState(() {
      _saving = true;
      _dialogError = null;
    });
    try {
      final response = await ref.read(adminApiProvider).createOrdersAdmin(
            email: _email.text.trim(),
            displayName: _displayName.text.trim(),
            phone: _phone.text.trim().isEmpty ? null : _phone.text.trim(),
            universityId: _universityId!,
            temporaryPassword: _password.text.isEmpty ? null : _password.text,
          );
      final password = '${response['temporaryPassword'] ?? ''}';
      // Discard immediately; the credential is never stored in app state.
      _password.clear();
      if (mounted) {
        Navigator.pop(context, _CreateResult(created: true, password: password));
      }
    } catch (e) {
      _password.clear();
      if (mounted) {
        setState(() {
          _saving = false;
          _dialogError = 'Could not create Orders Admin: ${describeError(e)}';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Create Orders Admin account'),
      content: SizedBox(
        width: 520,
        child: SingleChildScrollView(
          child: Form(
            key: _formKey,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                TextFormField(
                  controller: _email,
                  enabled: !_saving,
                  keyboardType: TextInputType.emailAddress,
                  decoration: const InputDecoration(labelText: 'Email'),
                  validator: (v) => (v == null || !v.contains('@')) ? 'Enter a valid email' : null,
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: _displayName,
                  enabled: !_saving,
                  decoration: const InputDecoration(labelText: 'Display name'),
                  validator: (v) => (v == null || v.trim().isEmpty) ? 'Required' : null,
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: _phone,
                  enabled: !_saving,
                  decoration: const InputDecoration(labelText: 'Phone (optional)'),
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: _password,
                  enabled: !_saving,
                  obscureText: true,
                  decoration: const InputDecoration(
                    labelText: 'Password (optional)',
                    helperText: 'Leave empty to let the Worker generate a one-time password.',
                  ),
                  validator: (v) =>
                      (v != null && v.isNotEmpty && v.length < 8) ? 'Use at least 8 characters' : null,
                ),
                const SizedBox(height: 16),
                UniversityFilter(
                  value: _universityId,
                  enabled: !_saving,
                  width: double.maxFinite,
                  testUniversities: widget.testUniversities,
                  onChanged: (value) => setState(() => _universityId = value),
                ),
                if (_dialogError != null) ...[
                  const SizedBox(height: 8),
                  Text(_dialogError!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
                ],
              ],
            ),
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: _saving ? null : () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: _saving ? null : _submit,
          child: Text(_saving ? 'Creating...' : 'Create'),
        ),
      ],
    );
  }
}
