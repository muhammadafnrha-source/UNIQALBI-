// Pricing rules, coupons and promotions management.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uniqalbi_design_system/design_system.dart';
import '../services/admin_api.dart';
import '../services/admin_auth.dart';

const _pricingRoles = <String>{'super_admin', 'platform_admin', 'finance_manager'};

class PricingPage extends StatelessWidget {
  const PricingPage({super.key});

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 3,
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('Pricing & Promotions', style: TextStyle(fontSize: 24, fontWeight: FontWeight.w700)),
            const SizedBox(height: 12),
            const TabBar(tabs: [
              Tab(text: 'Coupons', icon: Icon(Icons.local_offer)),
              Tab(text: 'Promotions', icon: Icon(Icons.campaign)),
              Tab(text: 'Platform Rules', icon: Icon(Icons.tune)),
            ]),
            const Expanded(
              child: TabBarView(children: [
                ConfigCrudTab(
                  collection: 'coupons',
                  label: 'Coupon',
                  fields: [
                    ConfigField('code', 'Code'),
                    ConfigField('type', 'Type (percent|fixed)', defaultValue: 'percent'),
                    ConfigField('valueMinor', 'Value (minor units)', isInt: true, defaultValue: '0'),
                    ConfigField('minOrderMinor', 'Min order (minor units)', isInt: true, defaultValue: '0'),
                    ConfigField('maxUses', 'Max uses', isInt: true, defaultValue: '100'),
                    ConfigField('expiresAt', 'Expires at (ISO 8601)'),
                    ConfigField('universityId', 'University ID (blank = all)'),
                  ],
                ),
                ConfigCrudTab(
                  collection: 'promotions',
                  label: 'Promotion',
                  fields: [
                    ConfigField('title', 'Title'),
                    ConfigField('description', 'Description'),
                    ConfigField('couponCode', 'Coupon code'),
                    ConfigField('startsAt', 'Starts at (ISO 8601)'),
                    ConfigField('endsAt', 'Ends at (ISO 8601)'),
                    ConfigField('universityId', 'University ID (blank = all)'),
                  ],
                ),
                PlatformRulesTab(),
              ]),
            ),
          ],
        ),
      ),
    );
  }
}

class ConfigField {
  final String key;
  final String label;
  final bool isInt;
  final String defaultValue;
  const ConfigField(this.key, this.label, {this.isInt = false, this.defaultValue = ''});
}

class ConfigCrudTab extends ConsumerStatefulWidget {
  final String collection;
  final String label;
  final List<ConfigField> fields;
  const ConfigCrudTab({super.key, required this.collection, required this.label, required this.fields});

  @override
  ConsumerState<ConfigCrudTab> createState() => _ConfigCrudTabState();
}

class _ConfigCrudTabState extends ConsumerState<ConfigCrudTab> {
  List<Map<String, dynamic>> _items = <Map<String, dynamic>>[];
  bool _loading = true;
  bool _saving = false;
  String? _error;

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
      final res = await ref.read(adminApiProvider).get('/admin/documents/${widget.collection}');
      final payload = res.data is Map ? (res.data as Map)['data'] : null;
      final rows = payload is List ? payload : const <dynamic>[];
      final items = <Map<String, dynamic>>[];
      for (final row in rows) {
        if (row is Map) items.add(Map<String, dynamic>.from(row));
      }
      if (!mounted) return;
      setState(() {
        _items = items;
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

  void _snack(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _edit(Map<String, dynamic>? doc) async {
    final data = doc ?? const <String, dynamic>{};
    final controllers = {
      for (final f in widget.fields)
        f.key: TextEditingController(text: '${data[f.key] ?? f.defaultValue}')
    };
    var active = data['active'] ?? true;
    final formKey = GlobalKey<FormState>();
    _saving = false;
    final saved = await showDialog<bool>(
      context: context,
      builder: (_) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: Text(doc == null ? 'Add ${widget.label}' : 'Edit ${widget.label}'),
          content: Form(
            key: formKey,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  ...widget.fields.map((f) => Padding(
                        padding: const EdgeInsets.only(bottom: 10),
                        child: TextFormField(
                          controller: controllers[f.key],
                          keyboardType: f.isInt ? TextInputType.number : TextInputType.text,
                          decoration: InputDecoration(labelText: f.label),
                          validator: (v) {
                            final value = v?.trim() ?? '';
                            if (f.key == 'code' || f.key == 'title') {
                              return value.isEmpty ? 'Required' : null;
                            }
                            if (f.isInt) {
                              final parsed = int.tryParse(value);
                              if (parsed == null) return 'Enter a whole number';
                              if (parsed < 0) return 'Must not be negative';
                            }
                            if (f.key == 'type' &&
                                value.isNotEmpty &&
                                value != 'percent' &&
                                value != 'fixed') {
                              return 'Use percent or fixed';
                            }
                            return null;
                          },
                        ),
                      )),
                  SwitchListTile(
                    title: const Text('Active'),
                    value: active,
                    onChanged: (v) => setDialogState(() => active = v),
                  ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
            ElevatedButton(
              onPressed: _saving
                  ? null
                  : () async {
                      if (!formKey.currentState!.validate()) return;
                      setDialogState(() => _saving = true);
                      final payload = <String, dynamic>{'active': active};
                      for (final f in widget.fields) {
                        final value = controllers[f.key]!.text.trim();
                        payload[f.key] = f.isInt ? int.parse(value) : value;
                      }
                      try {
                        final api = ref.read(adminApiProvider);
                        if (doc == null) {
                          await api.post('/admin/documents/${widget.collection}', data: payload);
                        } else {
                          final id = Uri.encodeComponent('${doc['id'] ?? ''}');
                          await api.patch('/admin/documents/${widget.collection}/$id', data: payload);
                        }
                        if (ctx.mounted) Navigator.pop(ctx, true);
                      } catch (e) {
                        if (ctx.mounted) {
                          ScaffoldMessenger.of(ctx).showSnackBar(
                            SnackBar(content: Text('${widget.label} save failed: ${describeError(e)}')),
                          );
                        }
                      } finally {
                        if (ctx.mounted) setDialogState(() => _saving = false);
                      }
                    },
              child: _saving
                  ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                  : const Text('Save'),
            ),
          ],
        ),
      ),
    );
    for (final controller in controllers.values) {
      controller.dispose();
    }
    if (saved == true) {
      _snack('${widget.label} saved');
      await _load();
    }
  }

  Future<void> _toggle(Map<String, dynamic> item) async {
    final id = '${item['id'] ?? ''}';
    if (id.isEmpty) return;
    final next = item['active'] == false;
    try {
      await ref.read(adminApiProvider).patch(
            '/admin/documents/${widget.collection}/${Uri.encodeComponent(id)}',
            data: {'active': next},
          );
      _snack('${widget.label} ${next ? 'activated' : 'deactivated'}');
      await _load();
    } catch (e) {
      _snack('Could not update ${widget.label.toLowerCase()}: ${describeError(e)}');
    }
  }

  Future<void> _delete(Map<String, dynamic> item) async {
    final id = '${item['id'] ?? ''}';
    if (id.isEmpty) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Delete ${widget.label.toLowerCase()}?'),
        content: Text(
          'Delete ${item['code'] ?? item['title'] ?? id}? This cannot be undone.',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Delete')),
        ],
      ),
    );
    if (confirmed != true) return;
    try {
      await ref.read(adminApiProvider).delete(
            '/admin/documents/${widget.collection}/${Uri.encodeComponent(id)}',
          );
      _snack('${widget.label} deleted');
      await _load();
    } catch (e) {
      _snack('Could not delete ${widget.label.toLowerCase()}: ${describeError(e)}');
    }
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Align(
          alignment: Alignment.centerRight,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: ElevatedButton.icon(
              onPressed: () => _edit(null),
              icon: const Icon(Icons.add),
              label: Text('Add ${widget.label}'),
            ),
          ),
        ),
        Expanded(
          child: _loading
              ? const LoadingState()
              : _error != null
                  ? ErrorState(
                      message: 'Could not load ${widget.collection}: $_error',
                      onRetry: _load,
                    )
                  : _items.isEmpty
                      ? EmptyState(
                          title: 'No ${widget.collection}',
                          subtitle: 'Add the first ${widget.label.toLowerCase()} to get started',
                          icon: Icons.local_offer_outlined,
                        )
                      : RefreshIndicator(
                          onRefresh: _load,
                          child: ListView.builder(
                            itemCount: _items.length,
                            itemBuilder: (_, i) {
                              final item = _items[i];
                              return GlassCard(
                                child: ListTile(
                                  leading: const Icon(Icons.local_offer, color: Color(0xFFFF6B00)),
                                  title: Text('${item['code'] ?? item['title'] ?? item['id'] ?? ''}'),
                                  subtitle: Text(widget.fields
                                      .take(4)
                                      .map((f) => '${f.key}: ${item[f.key] ?? ''}')
                                      .join(' • ')),
                                  trailing: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      IconButton(
                                        tooltip: item['active'] == false ? 'Activate' : 'Deactivate',
                                        onPressed: () => _toggle(item),
                                        icon: Icon(item['active'] == false
                                            ? Icons.toggle_off
                                            : Icons.toggle_on),
                                      ),
                                      IconButton(
                                        tooltip: 'Edit',
                                        onPressed: () => _edit(item),
                                        icon: const Icon(Icons.edit_outlined),
                                      ),
                                      IconButton(
                                        tooltip: 'Delete',
                                        onPressed: () => _delete(item),
                                        icon: const Icon(Icons.delete_outline),
                                      ),
                                    ],
                                  ),
                                ),
                              );
                            },
                          ),
                        ),
        ),
      ],
    );
  }
}

class PlatformRulesTab extends ConsumerStatefulWidget {
  const PlatformRulesTab({super.key});

  @override
  ConsumerState<PlatformRulesTab> createState() => _PlatformRulesTabState();
}

class _PlatformRulesTabState extends ConsumerState<PlatformRulesTab> {
  final _fee = TextEditingController();
  final _commission = TextEditingController();
  final _currency = TextEditingController();
  final _formKey = GlobalKey<FormState>();
  bool _loading = true;
  bool _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _fee.dispose();
    _commission.dispose();
    _currency.dispose();
    super.dispose();
  }

  static String _display(Object? value) {
    if (value is num) {
      if (value == value.roundToDouble()) return value.toInt().toString();
      return '$value';
    }
    return '${value ?? 0}';
  }

  static String? _validatePercent(String? value) {
    final parsed = double.tryParse(value?.trim() ?? '');
    if (parsed == null) return 'Enter a number';
    if (parsed < 0 || parsed > 100) return 'Must be between 0 and 100';
    return null;
  }

  static String? _validateCurrency(String? value) {
    final code = value?.trim() ?? '';
    if (!RegExp(r'^[A-Za-z]{3}$').hasMatch(code)) return 'Use a 3-letter code';
    return null;
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final res = await ref.read(adminApiProvider).get('/admin/pricing');
      final payload = res.data is Map ? (res.data as Map)['data'] : null;
      final data = payload is Map ? payload : const <dynamic, dynamic>{};
      _fee.text = _display(data['platformFeePercent'] ?? 0);
      _commission.text = _display(data['commissionPercent'] ?? 0);
      _currency.text = '${data['currency'] ?? 'LKR'}';
      if (!mounted) return;
      setState(() => _loading = false);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = describeError(e);
        _loading = false;
      });
    }
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    final role = ref.read(adminAuthGateProvider).session.role;
    if (role == null || !_pricingRoles.contains(role)) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Your role cannot change pricing rules')),
        );
      }
      return;
    }
    setState(() => _saving = true);
    try {
      await ref.read(adminApiProvider).dio.put('/admin/pricing', data: {
        'platformFeePercent': double.parse(_fee.text.trim()),
        'commissionPercent': double.parse(_commission.text.trim()),
        'currency': _currency.text.trim().toUpperCase(),
      });
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Pricing rules saved')),
        );
      }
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

  @override
  Widget build(BuildContext context) {
    final role = ref.watch(adminAuthGateProvider).session.role;
    final canEdit = role != null && _pricingRoles.contains(role);
    if (_loading) return const LoadingState();
    if (_error != null) {
      return ErrorState(message: 'Could not load pricing rules: $_error', onRetry: _load);
    }
    return Center(
      child: SizedBox(
        width: 480,
        child: SingleChildScrollView(
          child: GlassCard(
            child: Form(
              key: _formKey,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextFormField(
                    controller: _fee,
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    decoration: const InputDecoration(labelText: 'Platform fee (%)'),
                    validator: _validatePercent,
                  ),
                  const SizedBox(height: 12),
                  TextFormField(
                    controller: _commission,
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    decoration: const InputDecoration(labelText: 'Provider commission (%)'),
                    validator: _validatePercent,
                  ),
                  const SizedBox(height: 12),
                  TextFormField(
                    controller: _currency,
                    decoration: const InputDecoration(labelText: 'Currency code'),
                    validator: _validateCurrency,
                  ),
                  if (!canEdit) ...[
                    const SizedBox(height: 12),
                    const Text(
                      'Read-only: your role cannot change pricing rules.',
                      style: TextStyle(color: Colors.orangeAccent),
                    ),
                  ],
                  const SizedBox(height: 20),
                  ElevatedButton.icon(
                    onPressed: _saving || !canEdit ? null : _save,
                    icon: _saving
                        ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                        : const Icon(Icons.save),
                    label: const Text('Save pricing rules'),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
