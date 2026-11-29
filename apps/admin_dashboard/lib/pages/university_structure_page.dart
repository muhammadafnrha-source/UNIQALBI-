// Campus / faculty / department management through the audited Worker API.
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uniqalbi_design_system/design_system.dart';

import '../services/admin_api.dart';
import '../utils/admin_page_logic.dart';
import '../widgets/university_filter.dart';

class UniversityStructurePage extends StatelessWidget {
  const UniversityStructurePage({super.key});

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 3,
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('University Structure',
                style: TextStyle(fontSize: 24, fontWeight: FontWeight.w700)),
            const SizedBox(height: 8),
            const Text(
                'Manage campuses, faculties and departments across universities',
                style: TextStyle(color: Colors.grey)),
            const SizedBox(height: 12),
            const TabBar(
              tabs: [
                Tab(text: 'Campuses', icon: Icon(Icons.domain)),
                Tab(text: 'Faculties', icon: Icon(Icons.account_balance)),
                Tab(text: 'Departments', icon: Icon(Icons.business)),
              ],
            ),
            const Expanded(
              child: TabBarView(children: [
                CollectionCrudTab(
                    collection: 'campuses',
                    label: 'Campus',
                    fields: ['name', 'code', 'universityId']),
                CollectionCrudTab(
                    collection: 'faculties',
                    label: 'Faculty',
                    fields: ['name', 'code', 'universityId']),
                CollectionCrudTab(
                    collection: 'departments',
                    label: 'Department',
                    fields: ['name', 'code', 'facultyId', 'universityId']),
              ]),
            ),
          ],
        ),
      ),
    );
  }
}

class CollectionCrudTab extends ConsumerStatefulWidget {
  final String collection;
  final String label;
  final List<String> fields;

  const CollectionCrudTab(
      {super.key,
      required this.collection,
      required this.label,
      required this.fields});

  @override
  ConsumerState<CollectionCrudTab> createState() => _CollectionCrudTabState();
}

class _CollectionCrudTabState extends ConsumerState<CollectionCrudTab> {
  final _search = TextEditingController();
  String _query = '';
  String? _universityId;
  String? _deletingId;

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> _showEditor(DocumentSnapshot? doc) async {
    final data = doc?.data() as Map<String, dynamic>? ?? {};
    final controllers = {
      for (final f in widget.fields)
        f: TextEditingController(text: '${data[f] ?? ''}'),
    };
    String status = '${data['status'] ?? 'active'}';
    final formKey = GlobalKey<FormState>();
    bool saving = false;

    final saved = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: Text(
              doc == null ? 'Add ${widget.label}' : 'Edit ${widget.label}'),
          content: Form(
            key: formKey,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  ...widget.fields.map((f) => Padding(
                        padding: const EdgeInsets.only(bottom: 12),
                        child: TextFormField(
                          controller: controllers[f],
                          enabled: !saving,
                          decoration: InputDecoration(
                              labelText: f.replaceAll('Id', ' ID')),
                          validator: (v) =>
                              (f == 'name' && (v == null || v.trim().isEmpty))
                                  ? 'Required'
                                  : null,
                        ),
                      )),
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
                        for (final f in widget.fields)
                          f: controllers[f]!.text.trim(),
                        'status': status,
                      };
                      try {
                        if (doc == null) {
                          await ref.read(adminApiProvider).post(
                                '/admin/documents/${widget.collection}',
                                data: payload,
                              );
                        } else {
                          await ref.read(adminApiProvider).patch(
                                '/admin/documents/${widget.collection}/${doc.id}',
                                data: payload,
                              );
                        }
                        if (ctx.mounted) Navigator.pop(ctx, true);
                      } catch (e) {
                        if (ctx.mounted) {
                          setDialogState(() => saving = false);
                          ScaffoldMessenger.of(ctx).showSnackBar(
                            SnackBar(
                                content: Text(
                                    'Could not save ${widget.label}: ${_friendlyError(e)}')),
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
    for (final controller in controllers.values) {
      controller.dispose();
    }
    if (saved == true && mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('${widget.label} saved')));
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
    if (confirmed != true || _deletingId != null || !mounted) return;

    setState(() => _deletingId = doc.id);
    try {
      await ref
          .read(adminApiProvider)
          .delete('/admin/documents/${widget.collection}/${doc.id}');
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
      if (mounted) setState(() => _deletingId = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: LayoutBuilder(
            builder: (context, constraints) => Wrap(
              spacing: 12,
              runSpacing: 12,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                SizedBox(
                  width: constraints.maxWidth < 720 ? double.maxFinite : 260,
                  child: TextField(
                    controller: _search,
                    onChanged: (value) =>
                        setState(() => _query = value.trim().toLowerCase()),
                    enabled: _deletingId == null,
                    decoration: const InputDecoration(
                      hintText: 'Search',
                      prefixIcon: Icon(Icons.search),
                      border: OutlineInputBorder(),
                    ),
                  ),
                ),
                SizedBox(
                  width: constraints.maxWidth < 720 ? double.maxFinite : 220,
                  child: UniversityFilter(
                    value: _universityId,
                    enabled: _deletingId == null,
                    onChanged: (value) => setState(() => _universityId = value),
                  ),
                ),
                ElevatedButton.icon(
                  onPressed: _deletingId == null ? () => _showEditor(null) : null,
                  icon: const Icon(Icons.add),
                  label: Text('Add ${widget.label}'),
                ),
              ],
            ),
          ),
        ),
        Expanded(
          child: StreamBuilder<QuerySnapshot>(
            stream: FirebaseFirestore.instance
                .collection(widget.collection)
                .snapshots(),
            builder: (ctx, snap) {
              if (snap.connectionState == ConnectionState.waiting)
                return const LoadingState();
              if (snap.hasError) {
                return ErrorState(
                  message: 'Could not load ${widget.collection}: ${snap.error}',
                  onRetry: () => setState(() {}),
                );
              }
              final docs = snap.data?.docs ?? [];
              final visible = docs.where((d) {
                final data = d.data() as Map<String, dynamic>;
                if (!documentTargetsUniversity(data, _universityId)) return false;
                if (_query.isEmpty) return true;
                return '${data['name'] ?? ''} ${data['code'] ?? ''} ${data['universityId'] ?? ''} '
                        '${data['facultyId'] ?? ''} ${data['status'] ?? ''}'
                    .toLowerCase()
                    .contains(_query);
              }).toList()
                ..sort((a, b) {
                  final ad = a.data() as Map<String, dynamic>;
                  final bd = b.data() as Map<String, dynamic>;
                  return '${ad['name'] ?? ''}'
                      .toLowerCase()
                      .compareTo('${bd['name'] ?? ''}'.toLowerCase());
                });
              if (visible.isEmpty) {
                return EmptyState(
                  title: _query.isEmpty && _universityId == null
                      ? 'No ${widget.collection}'
                      : 'No matches for the current filters',
                  subtitle: 'Try a different university or search term.',
                  icon: Icons.domain_outlined,
                );
              }
              return ListView.builder(
                itemCount: visible.length,
                itemBuilder: (_, i) {
                  final d = visible[i];
                  final data = d.data() as Map<String, dynamic>;
                  final deleting = _deletingId == d.id;
                  return GlassCard(
                    child: ListTile(
                      leading: const Icon(Icons.account_tree,
                          color: Color(0xFFFF6B00)),
                      title: Text('${data['name'] ?? d.id}'),
                      subtitle: Text(
                        '${data['code'] ?? ''} • ${data['universityId'] ?? data['facultyId'] ?? ''} • ${data['status'] ?? ''}',
                      ),
                      trailing: deleting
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
                                  tooltip: 'Edit',
                                  onPressed: () => _showEditor(d),
                                  icon: const Icon(Icons.edit_outlined),
                                ),
                                IconButton(
                                  tooltip: 'Delete',
                                  onPressed: () => _delete(d),
                                  icon: const Icon(Icons.delete_outline),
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
