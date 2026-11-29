// Platform configuration editor. Keys are loaded from the Worker; values are
// always saved through `/admin/config/{key}` with an immutable audit entry.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uniqalbi_design_system/design_system.dart';

import '../services/admin_api.dart';
import '../services/admin_auth.dart';
import '../utils/admin_page_logic.dart';
import '../widgets/university_filter.dart';

class SettingsPage extends ConsumerStatefulWidget {
  const SettingsPage({super.key});

  @override
  ConsumerState<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends ConsumerState<SettingsPage> {
  List<String> _keys = AdminApi.defaultConfigKeys;
  String _selectedKey = 'app';
  String? _universityId;
  Map<String, dynamic> _values = const <String, dynamic>{};
  final Map<String, TextEditingController> _controllers = {};
  bool _loading = true;
  bool _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _loadKeys();
  }

  @override
  void dispose() {
    for (final controller in _controllers.values) {
      controller.dispose();
    }
    _controllers.clear();
    super.dispose();
  }

  Future<void> _loadKeys() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final keys = await ref.read(adminApiProvider).listConfigKeys();
      final all = <String>{...AdminApi.defaultConfigKeys, ...keys}.toList()..sort();
      if (!mounted) return;
      setState(() {
        _keys = all;
        if (!all.contains(_selectedKey)) _selectedKey = all.first;
      });
      await _loadConfig();
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = describeError(e);
        _loading = false;
      });
    }
  }

  Future<void> _loadConfig() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final values = await ref.read(adminApiProvider).getConfig(
            _selectedKey,
            universityId: _universityId,
          );
      for (final controller in _controllers.values) {
        controller.dispose();
      }
      _controllers.clear();
      for (final entry in configFieldStrings(values).entries) {
        _controllers[entry.key] = TextEditingController(text: entry.value);
      }
      if (!mounted) return;
      setState(() {
        _values = values;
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

  Future<void> _save() async {
    if (_saving) return;
    final role = ref.read(adminAuthGateProvider).session.role;
    if (role == null || !platformAdminRoles.contains(role)) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Your role cannot change configuration')),
        );
      }
      return;
    }
    setState(() => _saving = true);
    try {
      final payload = <String, dynamic>{};
      for (final entry in _controllers.entries) {
        payload[entry.key] =
            parseConfigField(entry.value.text, original: _values[entry.key]);
      }
      await ref.read(adminApiProvider).saveConfig(
            _selectedKey,
            payload,
            universityId: _universityId,
          );
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('Configuration saved')));
      }
      await _loadConfig();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Save failed: ${describeError(e)}')),
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _addField() async {
    final key = TextEditingController();
    final value = TextEditingController();
    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Add configuration value'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: key,
              decoration: const InputDecoration(labelText: 'Key'),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: value,
              decoration: const InputDecoration(labelText: 'Value'),
            ),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Add')),
        ],
      ),
    );
    if (saved == true && key.text.trim().isNotEmpty && mounted) {
      setState(() {
        _controllers[key.text.trim()] = TextEditingController(text: value.text);
      });
    }
    key.dispose();
    value.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final role = ref.watch(adminAuthGateProvider.select((gate) => gate.session.role));
    if (role == null || !platformAdminRoles.contains(role)) {
      return const Padding(
        padding: EdgeInsets.all(24),
        child: EmptyState(
          title: 'Settings are restricted',
          subtitle: 'Only platform administrators can view or edit configuration.',
          icon: Icons.lock_outline,
        ),
      );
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
              const Text('Settings', style: TextStyle(fontSize: 24, fontWeight: FontWeight.w700)),
              SizedBox(
                width: 200,
                child: DropdownButtonFormField<String>(
                  value: _selectedKey,
                  isDense: true,
                  decoration: const InputDecoration(labelText: 'Config key', isDense: true),
                  items: _keys
                      .map((key) => DropdownMenuItem<String>(value: key, child: Text(key)))
                      .toList(),
                  onChanged: _saving
                      ? null
                      : (value) {
                          if (value == null) return;
                          setState(() => _selectedKey = value);
                          _loadConfig();
                        },
                ),
              ),
              SizedBox(
                width: 220,
                child: UniversityFilter(
                  value: _universityId,
                  enabled: !_saving,
                  onChanged: (value) {
                    setState(() => _universityId = value);
                    _loadConfig();
                  },
                ),
              ),
              FilledButton.icon(
                onPressed: _saving ? null : _addField,
                icon: const Icon(Icons.add),
                label: const Text('Add value'),
              ),
              FilledButton.icon(
                onPressed: _saving || _loading || _controllers.isEmpty ? null : _save,
                icon: _saving
                    ? const SizedBox(
                        width: 14,
                        height: 14,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.save_outlined),
                label: const Text('Save'),
              ),
            ],
          ),
          const SizedBox(height: 16),
          Expanded(
            child: _loading
                ? const LoadingState()
                : _error != null
                    ? ErrorState(message: 'Could not load configuration: $_error', onRetry: _loadConfig)
                    : _controllers.isEmpty
                        ? EmptyState(
                            title: 'No values for $_selectedKey',
                            subtitle: 'Add a value to create this configuration document.',
                            icon: Icons.settings_outlined,
                          )
                        : ListView.separated(
                            itemCount: _controllers.length,
                            separatorBuilder: (_, __) => const SizedBox(height: 12),
                            itemBuilder: (_, i) {
                              final entry = _controllers.entries.elementAt(i);
                              final original = _values[entry.key];
                              final type = original is bool
                                  ? 'boolean'
                                  : original is num
                                      ? 'number'
                                      : original is List || original is Map
                                          ? 'JSON'
                                          : 'text';
                              return GlassCard(
                                child: Padding(
                                  padding: const EdgeInsets.all(12),
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        '${entry.key}  •  $type',
                                        style: const TextStyle(
                                            fontWeight: FontWeight.w600, fontSize: 13),
                                      ),
                                      const SizedBox(height: 8),
                                      TextField(
                                        controller: entry.value,
                                        enabled: !_saving,
                                        maxLines: original is List || original is Map ? 4 : 1,
                                        decoration: const InputDecoration(
                                          border: OutlineInputBorder(),
                                          isDense: true,
                                        ),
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
