// Provider account administration. All account/status mutations are performed
// by the Worker; temporary passwords are shown only once and never persisted.
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uniqalbi_design_system/design_system.dart';
import 'package:uniqalbi_shared_models/shared_models.dart';

import '../services/admin_api.dart';
import '../utils/admin_page_logic.dart';
import '../widgets/university_filter.dart';

class ProvidersPage extends ConsumerStatefulWidget {
  const ProvidersPage({super.key});

  @override
  ConsumerState<ProvidersPage> createState() => _ProvidersPageState();
}

class _ProvidersPageState extends ConsumerState<ProvidersPage> {
  String? _universityId;
  String? _statusFilter;
  String _query = '';
  final _search = TextEditingController();
  List<Map<String, dynamic>> _providers = const [];
  bool _loading = true;
  String? _error;
  String? _busyId;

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
      final items = await ref.read(adminApiProvider).listProviders(
            universityId: _universityId,
            status: _statusFilter,
          );
      if (!mounted) return;
      setState(() {
        _providers = items;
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

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _showOneTimePassword(String password, String title) async {
    if (!mounted || password.isEmpty) return;
    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: const Text(
          'Copy this temporary password now. It will not be shown again.',
        ),
        actions: [
          SelectableText(password, style: const TextStyle(fontFamily: 'monospace')),
          FilledButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Done'),
          ),
        ],
      ),
    );
  }

  Future<void> _create() async {
    final email = TextEditingController();
    final displayName = TextEditingController();
    final phone = TextEditingController();
    final password = TextEditingController();
    String? universityId;
    List<String> categoryKeys = [];
    bool saving = false;
    String? dialogError;
    final formKey = GlobalKey<FormState>();

    final created = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) => StatefulBuilder(
        builder: (dialogContext, setDialogState) => AlertDialog(
          title: const Text('Create provider account'),
          content: SizedBox(
            width: 520,
            child: SingleChildScrollView(
              child: Form(
                key: formKey,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    TextFormField(
                      controller: email,
                      enabled: !saving,
                      keyboardType: TextInputType.emailAddress,
                      decoration: const InputDecoration(labelText: 'Email'),
                      validator: (v) => (v == null || !v.contains('@')) ? 'Enter a valid email' : null,
                    ),
                    const SizedBox(height: 12),
                    TextFormField(
                      controller: displayName,
                      enabled: !saving,
                      decoration: const InputDecoration(labelText: 'Display name'),
                      validator: (v) => (v == null || v.trim().isEmpty) ? 'Required' : null,
                    ),
                    const SizedBox(height: 12),
                    TextFormField(
                      controller: phone,
                      enabled: !saving,
                      decoration: const InputDecoration(labelText: 'Phone (optional)'),
                    ),
                    const SizedBox(height: 12),
                    TextFormField(
                      controller: password,
                      enabled: !saving,
                      obscureText: true,
                      decoration: const InputDecoration(
                        labelText: 'Temporary password',
                        helperText: 'Shown once after creation; never stored by the dashboard.',
                      ),
                      validator: (v) => (v == null || v.length < 8) ? 'Use at least 8 characters' : null,
                    ),
                    const SizedBox(height: 16),
                    UniversityFilter(
                      value: universityId,
                      enabled: !saving,
                      width: double.maxFinite,
                      onChanged: (value) => setDialogState(() => universityId = value),
                    ),
                    const SizedBox(height: 16),
                    _CategoryPicker(
                      selected: categoryKeys,
                      enabled: !saving,
                      onChanged: (value) => setDialogState(() => categoryKeys = value),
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
              onPressed: saving
                  ? null
                  : () async {
                      if (!formKey.currentState!.validate()) return;
                      if (universityId == null || universityId!.isEmpty) {
                        setDialogState(() => dialogError = 'Select a university');
                        return;
                      }
                      setDialogState(() => saving = true);
                      try {
                        final response = await ref.read(adminApiProvider).createProvider(
                              email: email.text.trim(),
                              displayName: displayName.text.trim(),
                              phone: phone.text.trim().isEmpty ? null : phone.text.trim(),
                              universityId: universityId!,
                              serviceCategoryKeys: categoryKeys,
                              temporaryPassword: password.text,
                            );
                        // Discard the credential immediately after the request.
                        password.clear();
                        if (dialogContext.mounted) Navigator.pop(dialogContext, true);
                        await _showOneTimePassword(
                          '${response['temporaryPassword'] ?? ''}',
                          'Provider created',
                        );
                      } catch (e) {
                        password.clear();
                        if (dialogContext.mounted) {
                          setDialogState(() {
                            saving = false;
                            dialogError = 'Could not create provider: ${describeError(e)}';
                          });
                        }
                      }
                    },
              child: Text(saving ? 'Creating...' : 'Create'),
            ),
          ],
        ),
      ),
    );
    email.dispose();
    displayName.dispose();
    phone.dispose();
    password.dispose();
    if (created == true) await _load();
  }

  Future<void> _edit(Map<String, dynamic> provider) async {
    final profile = ProviderProfile.fromJson(provider);
    String? universityId = profile.universityId.isEmpty ? null : profile.universityId;
    List<String> categoryKeys = List<String>.from(profile.serviceCategoryKeys);
    String status = profile.status;
    bool approved = profile.approved;
    bool saving = false;
    String? dialogError;

    final saved = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) => StatefulBuilder(
        builder: (dialogContext, setDialogState) => AlertDialog(
          title: Text('Edit ${profile.displayName.isEmpty ? profile.email : profile.displayName}'),
          content: SizedBox(
            width: 520,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  UniversityFilter(
                    value: universityId,
                    enabled: !saving,
                    width: double.maxFinite,
                    onChanged: (value) => setDialogState(() => universityId = value),
                  ),
                  const SizedBox(height: 16),
                  _CategoryPicker(
                    selected: categoryKeys,
                    enabled: !saving,
                    onChanged: (value) => setDialogState(() => categoryKeys = value),
                  ),
                  const SizedBox(height: 16),
                  DropdownButtonFormField<String>(
                    value: status,
                    decoration: const InputDecoration(labelText: 'Status'),
                    items: const ['pending', 'active', 'suspended', 'disabled']
                        .map((s) => DropdownMenuItem(value: s, child: Text(s)))
                        .toList(),
                    onChanged: saving ? null : (value) => setDialogState(() => status = value ?? 'pending'),
                  ),
                  const SizedBox(height: 8),
                  SwitchListTile(
                    title: const Text('Approved'),
                    value: approved,
                    onChanged: saving ? null : (value) => setDialogState(() => approved = value),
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
          actions: [
            TextButton(
              onPressed: saving ? null : () => Navigator.pop(dialogContext, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: saving
                  ? null
                  : () async {
                      setDialogState(() => saving = true);
                      try {
                        await ref.read(adminApiProvider).updateProvider(profile.uid, <String, dynamic>{
                          if (universityId != null) 'universityId': universityId,
                          'serviceCategoryKeys': categoryKeys,
                          'status': status,
                          'approved': approved,
                        });
                        if (dialogContext.mounted) Navigator.pop(dialogContext, true);
                      } catch (e) {
                        if (dialogContext.mounted) {
                          setDialogState(() {
                            saving = false;
                            dialogError = 'Could not save provider: ${describeError(e)}';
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

  Future<void> _changeStatus(Map<String, dynamic> provider, String status, {bool? approved}) async {
    final uid = '${provider['uid'] ?? provider['id'] ?? ''}';
    if (uid.isEmpty || _busyId != null) return;
    setState(() => _busyId = uid);
    try {
      await ref.read(adminApiProvider).updateProvider(uid, <String, dynamic>{
        'status': status,
        if (approved != null) 'approved': approved,
      });
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Provider $status')),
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

  Future<void> _resetPassword(Map<String, dynamic> provider) async {
    final uid = '${provider['uid'] ?? provider['id'] ?? ''}';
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
      final response = await ref.read(adminApiProvider).resetProviderPassword(uid);
      await _showOneTimePassword(
        '${response['temporaryPassword'] ?? ''}',
        'Temporary password',
      );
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

  Future<void> _delete(Map<String, dynamic> provider) async {
    final uid = '${provider['uid'] ?? provider['id'] ?? ''}';
    if (uid.isEmpty || _busyId != null) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete provider account?'),
        content: const Text('This removes the Auth account and provider profile. It is audited.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: FilledButton.styleFrom(backgroundColor: Colors.redAccent),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() => _busyId = uid);
    try {
      await ref.read(adminApiProvider).deleteProvider(uid);
      await _load();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Delete failed: ${describeError(e)}')),
        );
      }
    } finally {
      if (mounted) setState(() => _busyId = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final visible = filterAdminDocuments(
      documents: _providers,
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
              const Text('Providers', style: TextStyle(fontSize: 24, fontWeight: FontWeight.w700)),
              ElevatedButton.icon(
                onPressed: _busyId == null ? _create : null,
                icon: const Icon(Icons.person_add_alt_1),
                label: const Text('Create provider'),
              ),
              IconButton(
                tooltip: 'Refresh',
                onPressed: _load,
                icon: const Icon(Icons.refresh),
              ),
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
                      labelText: 'Search providers',
                      prefixIcon: Icon(Icons.search),
                      isDense: true,
                    ),
                  ),
                ),
                SizedBox(
                  width: constraints.maxWidth < 720 ? double.maxFinite : 220,
                  child: UniversityFilter(
                    value: _universityId,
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
                    decoration: const InputDecoration(labelText: 'Status', isDense: true),
                    items: const [
                      DropdownMenuItem<String?>(value: null, child: Text('All')),
                      DropdownMenuItem<String?>(value: 'pending', child: Text('Pending')),
                      DropdownMenuItem<String?>(value: 'active', child: Text('Active')),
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
                    ? ErrorState(message: 'Could not load providers: $_error', onRetry: _load)
                    : visible.isEmpty
                        ? EmptyState(
                            title: _query.isEmpty && _universityId == null && _statusFilter == null
                                ? 'No providers yet'
                                : 'No providers match the current filters',
                            subtitle: 'Create a provider to assign categories and a university.',
                            icon: Icons.badge_outlined,
                          )
                        : ListView.separated(
                            itemCount: visible.length,
                            separatorBuilder: (_, __) => const SizedBox(height: 8),
                            itemBuilder: (_, i) {
                              final provider = visible[i];
                              final profile = ProviderProfile.fromJson(provider);
                              final uid = profile.uid;
                              final busy = _busyId == uid;
                              return GlassCard(
                                child: ListTile(
                                  leading: const Icon(Icons.store, color: Color(0xFFFF6B00)),
                                  title: Text(
                                      profile.displayName.isEmpty ? profile.email : profile.displayName),
                                  subtitle: Text(
                                    '${profile.email} • ${profile.universityId.isEmpty ? 'No university' : profile.universityId} • '
                                    '${profile.status}${profile.approved ? ' • approved' : ''} • '
                                    '${profile.serviceCategoryKeys.isEmpty ? 'no categories' : profile.serviceCategoryKeys.join(', ')}',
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
                                            TextButton(
                                              onPressed: () => _changeStatus(
                                                provider,
                                                'active',
                                                approved: true,
                                              ),
                                              child: const Text('Approve'),
                                            ),
                                            TextButton(
                                              onPressed: () => _changeStatus(provider, 'suspended'),
                                              child: const Text('Suspend'),
                                            ),
                                            TextButton(
                                              onPressed: () => _changeStatus(provider, 'disabled'),
                                              child: const Text('Disable'),
                                            ),
                                            IconButton(
                                              tooltip: 'Reset password',
                                              icon: const Icon(Icons.key_outlined),
                                              onPressed: () => _resetPassword(provider),
                                            ),
                                            IconButton(
                                              tooltip: 'Edit assignments',
                                              icon: const Icon(Icons.edit_outlined),
                                              onPressed: () => _edit(provider),
                                            ),
                                            IconButton(
                                              tooltip: 'Delete',
                                              icon: const Icon(Icons.delete_outline),
                                              onPressed: () => _delete(provider),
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

class _CategoryPicker extends StatelessWidget {
  final List<String> selected;
  final bool enabled;
  final ValueChanged<List<String>> onChanged;

  const _CategoryPicker({
    required this.selected,
    required this.enabled,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<QuerySnapshot>(
      stream: FirebaseFirestore.instance.collection('service_categories').snapshots(),
      builder: (context, snapshot) {
        final docs = snapshot.data?.docs ?? const <QueryDocumentSnapshot>[];
        final ids = docs.map((d) => d.id).toList();
        final options = <String>[
          ...selected.where((key) => !ids.contains(key)),
          ...ids,
        ];
        return InputDecorator(
          decoration: const InputDecoration(
            labelText: 'Service categories',
            helperText: 'Provider writes are limited to assigned categories by the Worker.',
            border: OutlineInputBorder(),
          ),
          child: Wrap(
            spacing: 8,
            children: [
              ...options.map((key) {
                final data = docs
                    .where((d) => d.id == key)
                    .map((d) => d.data() as Map<String, dynamic>?)
                    .firstOrNull;
                return FilterChip(
                  label: Text('${data?['name'] ?? key}'),
                  selected: selected.contains(key),
                  onSelected: enabled
                      ? (value) {
                          final next = List<String>.from(selected);
                          if (value) {
                            if (!next.contains(key)) next.add(key);
                          } else {
                            next.remove(key);
                          }
                          onChanged(next);
                        }
                      : null,
                );
              }),
              if (options.isEmpty)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 8),
                  child: Text('No service categories available'),
                ),
            ],
          ),
        );
      },
    );
  }
}
