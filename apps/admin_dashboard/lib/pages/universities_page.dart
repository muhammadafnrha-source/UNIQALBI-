import 'package:flutter/material.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uniqalbi_design_system/design_system.dart';
import '../services/admin_api.dart';

class UniversitiesPage extends ConsumerStatefulWidget {
  const UniversitiesPage({super.key});

  @override
  ConsumerState<UniversitiesPage> createState() => _UniversitiesPageState();
}

class _UniversitiesPageState extends ConsumerState<UniversitiesPage> {
  final _name = TextEditingController();
  final _slug = TextEditingController();
  final _domains = TextEditingController();
  final _search = TextEditingController();
  String _query = '';
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _name.dispose();
    _slug.dispose();
    _domains.dispose();
    _search.dispose();
    super.dispose();
  }

  Future<void> _add() async {
    final name = _name.text.trim();
    if (name.isEmpty || _saving) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await ref.read(adminApiProvider).post('/admin/universities', data: {
        'name': name,
        'slug': _slug.text.trim().isEmpty
            ? name.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]+'), '-')
            : _slug.text.trim(),
        'status': 'active',
        'emailDomains': _domains.text
            .split(',')
            .map((e) => e.trim())
            .where((e) => e.isNotEmpty)
            .toList(),
      });
      if (!mounted) return;
      _name.clear();
      _slug.clear();
      _domains.clear();
      Navigator.pop(context);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('University added. Students will see it immediately.')),
      );
    } catch (e) {
      if (mounted) setState(() => _error = describeError(e));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _updateStatus(DocumentSnapshot doc) async {
    final current = doc['status'] as String? ?? 'active';
    final next = current == 'active' ? 'inactive' : 'active';
    try {
      await ref.read(adminApiProvider).patch('/admin/universities/${doc.id}', data: {'status': next});
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Status set to $next')));
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(describeError(e))));
    }
  }

  Future<void> _delete(DocumentSnapshot doc) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete university?'),
        content: Text('Remove ${doc['name'] ?? 'this university'}? This cannot be undone.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Delete')),
        ],
      ),
    );
    if (confirmed != true) return;
    try {
      await ref.read(adminApiProvider).delete('/admin/universities/${doc.id}');
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('University deleted')));
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(describeError(e))));
    }
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(children: [
            const Text('Universities', style: TextStyle(fontSize: 24, fontWeight: FontWeight.w700)),
            const Spacer(),
            GlassButton(icon: Icons.add, label: 'Add University', onPressed: () {
              setState(() => _error = null);
              showDialog(
                context: context,
                builder: (_) => AlertDialog(
                  title: const Text('Add University'),
                  content: Column(mainAxisSize: MainAxisSize.min, children: [
                    TextField(controller: _name, decoration: const InputDecoration(labelText: 'Name')),
                    const SizedBox(height: 8),
                    TextField(controller: _slug, decoration: const InputDecoration(labelText: 'Slug (optional)')),
                    const SizedBox(height: 8),
                    TextField(
                      controller: _domains,
                      decoration: const InputDecoration(
                        labelText: 'Email domains (comma separated)',
                        helperText: 'Students with these domains can join this university',
                      ),
                    ),
                    if (_error != null) ...[
                      const SizedBox(height: 8),
                      Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
                    ],
                  ]),
                  actions: [
                    TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
                    ElevatedButton(
                      onPressed: _saving ? null : _add,
                      child: Text(_saving ? 'Saving...' : 'Add'),
                    ),
                  ],
                ),
              );
            }),
          ]),
          const SizedBox(height: 12),
          TextField(
            controller: _search,
            onChanged: (value) => setState(() => _query = value.trim().toLowerCase()),
            decoration: const InputDecoration(
              labelText: 'Search universities',
              prefixIcon: Icon(Icons.search),
              isDense: true,
            ),
          ),
          const SizedBox(height: 16),
          Expanded(
            child: StreamBuilder<QuerySnapshot>(
              // No orderBy: documents written by older scripts may not have a
              // createdAt field and would otherwise never appear in this list.
              stream: FirebaseFirestore.instance.collection('universities').snapshots(),
              builder: (ctx, snap) {
                if (snap.connectionState == ConnectionState.waiting) return const LoadingState();
                if (snap.hasError) {
                  return ErrorState(
                    message: 'Could not load universities: ${snap.error}',
                    onRetry: () => setState(() {}),
                  );
                }
                final docs = snap.data?.docs ?? [];
                final visible = docs.where((d) {
                  if (_query.isEmpty) return true;
                  final data = d.data() as Map<String, dynamic>;
                  return '${data['name'] ?? ''}'.toLowerCase().contains(_query) ||
                      '${data['slug'] ?? ''}'.toLowerCase().contains(_query);
                }).toList()
                  ..sort((a, b) => '${a['name'] ?? ''}'.toLowerCase().compareTo('${b['name'] ?? ''}'.toLowerCase()));
                if (visible.isEmpty) {
                  return const EmptyState(
                    title: 'No universities',
                    subtitle: 'Add your first university',
                    icon: Icons.school_outlined,
                  );
                }
                return ListView.builder(
                  itemCount: visible.length,
                  itemBuilder: (_, i) {
                    final doc = visible[i];
                    final d = doc.data() as Map<String, dynamic>;
                    final status = d['status'] ?? 'active';
                    return GlassCard(child: ListTile(
                      leading: const Icon(Icons.school, color: Color(0xFFFF6B00)),
                      title: Text(d['name'] ?? ''),
                      subtitle: Text('${d['slug'] ?? ''} • Status: $status'),
                      trailing: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          TextButton(
                            onPressed: () => _updateStatus(doc),
                            child: Text(status == 'active' ? 'Deactivate' : 'Activate'),
                          ),
                          IconButton(
                            tooltip: 'Delete university',
                            icon: const Icon(Icons.delete_outline),
                            onPressed: () => _delete(doc),
                          ),
                        ],
                      ),
                    ));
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
