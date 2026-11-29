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
  final List<Map<String, dynamic>>? testCategories;
  final List<Map<String, dynamic>>? testUniversities;

  const ProvidersPage({super.key, this.testCategories, this.testUniversities});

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
    final result = await showDialog<_CreateProviderResult>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) => _CreateProviderDialog(
        ref: ref,
        testCategories: widget.testCategories,
        testUniversities: widget.testUniversities,
      ),
    );
    if (result == null || !result.created || !mounted) return;
    if (result.temporaryPassword == null || result.temporaryPassword!.isEmpty) {
      // A single message avoids hiding the warning behind a queued snackbar.
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Provider created but no one-time password was returned. Reset the password to get a new one.',
          ),
        ),
      );
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Provider created')),
      );
      await _showOneTimePassword(result.temporaryPassword!, 'Provider created');
    }
    await _load();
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
                    testUniversities: widget.testUniversities,
                    onChanged: (value) => setDialogState(() => universityId = value),
                  ),
                  const SizedBox(height: 16),
                  _CategoryPicker(
                    selected: categoryKeys,
                    enabled: !saving,
                    onChanged: (value) => setDialogState(() => categoryKeys = value),
                    testCategories: widget.testCategories,
                  ),
                  const SizedBox(height: 16),
                  DropdownButtonFormField<String>(
                    value: status,
                    isExpanded: true,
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
                      if (categoryKeys.isEmpty) {
                        setDialogState(
                          () => dialogError = 'Select at least one service category',
                        );
                        return;
                      }
                      setDialogState(() {
                        saving = true;
                        dialogError = null;
                      });
                      try {
                        await ref.read(adminApiProvider).updateProvider(profile.uid, <String, dynamic>{
                          if (universityId != null) 'universityId': universityId,
                          'serviceCategoryKeys': categoryKeys,
                          'status': status,
                          'approved': approved,
                        });
                        if (dialogContext.mounted) Navigator.pop(dialogContext, true);
                        if (!mounted) return;
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(content: Text('Provider updated')),
                        );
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
  final List<Map<String, dynamic>>? testCategories;

  const _CategoryPicker({
    required this.selected,
    required this.enabled,
    required this.onChanged,
    this.testCategories,
  });

  Widget _buildPicker(
    BuildContext context,
    List<String> options,
    Map<String, Map<String, dynamic>?> dataById,
  ) {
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
            final data = dataById[key];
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
  }

  @override
  Widget build(BuildContext context) {
    final injected = testCategories;
    if (injected != null) {
      final ids = injected
          .map((c) => '${c['id'] ?? c['key'] ?? ''}')
          .where((id) => id.isNotEmpty)
          .toList();
      final options = <String>[...selected.where((key) => !ids.contains(key)), ...ids];
      final dataById = <String, Map<String, dynamic>?>{
        for (final c in injected)
          '${c['id'] ?? c['key'] ?? ''}': c,
      };
      return _buildPicker(context, options, dataById);
    }

    return StreamBuilder<QuerySnapshot>(
      stream: FirebaseFirestore.instance.collection('service_categories').snapshots(),
      builder: (context, snapshot) {
        final docs = snapshot.data?.docs ?? const <QueryDocumentSnapshot>[];
        final ids = docs.map((d) => d.id).toList();
        final options = <String>[
          ...selected.where((key) => !ids.contains(key)),
          ...ids,
        ];
        final dataById = <String, Map<String, dynamic>?>{
          for (final doc in docs) doc.id: doc.data() as Map<String, dynamic>?,
        };
        return _buildPicker(context, options, dataById);
      },
    );
  }
}

class _CreateProviderResult {
  const _CreateProviderResult({required this.created, this.temporaryPassword});

  final bool created;
  final String? temporaryPassword;
}

/// Owns its text controllers so they are disposed with the dialog route, not
/// while the dismiss animation still has fields mounted.
class _CreateProviderDialog extends StatefulWidget {
  const _CreateProviderDialog({
    required this.ref,
    required this.testCategories,
    required this.testUniversities,
  });

  final WidgetRef ref;
  final List<Map<String, dynamic>>? testCategories;
  final List<Map<String, dynamic>>? testUniversities;

  @override
  State<_CreateProviderDialog> createState() => _CreateProviderDialogState();
}

class _CreateProviderDialogState extends State<_CreateProviderDialog> {
  final _email = TextEditingController();
  final _displayName = TextEditingController();
  final _phone = TextEditingController();
  final _password = TextEditingController();
  final _formKey = GlobalKey<FormState>();
  String? _universityId;
  List<String> _categoryKeys = [];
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
    if (_categoryKeys.isEmpty) {
      setState(() => _dialogError = 'Select at least one service category');
      return;
    }
    setState(() {
      _saving = true;
      _dialogError = null;
    });
    try {
      final response = await widget.ref.read(adminApiProvider).createProvider(
            email: _email.text.trim(),
            displayName: _displayName.text.trim(),
            phone: _phone.text.trim().isEmpty ? null : _phone.text.trim(),
            universityId: _universityId!,
            serviceCategoryKeys: _categoryKeys,
            temporaryPassword: _password.text,
          );
      final temporaryPassword = '${response['temporaryPassword'] ?? ''}';
      // Discard the credential immediately after the request. The dialog owns
      // the controller, so clearing here cannot touch a disposed controller.
      _password.clear();
      if (mounted) {
        Navigator.pop(
          context,
          _CreateProviderResult(created: true, temporaryPassword: temporaryPassword),
        );
      }
    } catch (e) {
      _password.clear();
      if (mounted) {
        setState(() {
          _saving = false;
          _dialogError = 'Could not create provider: ${describeError(e)}';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Create provider account'),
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
                    labelText: 'Temporary password',
                    helperText: 'Shown once after creation; never stored by the dashboard.',
                  ),
                  validator: (v) => (v == null || v.length < 8) ? 'Use at least 8 characters' : null,
                ),
                const SizedBox(height: 16),
                UniversityFilter(
                  value: _universityId,
                  enabled: !_saving,
                  width: double.maxFinite,
                  testUniversities: widget.testUniversities,
                  onChanged: (value) => setState(() => _universityId = value),
                ),
                const SizedBox(height: 16),
                _CategoryPicker(
                  selected: _categoryKeys,
                  enabled: !_saving,
                  onChanged: (value) => setState(() => _categoryKeys = value),
                  testCategories: widget.testCategories,
                ),
                if (_dialogError != null) ...[
                  const SizedBox(height: 8),
                  Text(_dialogError!,
                      style: TextStyle(color: Theme.of(context).colorScheme.error)),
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
