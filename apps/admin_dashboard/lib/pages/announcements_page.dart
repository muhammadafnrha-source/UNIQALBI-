// Announcement management: audited Worker CRUD with live Firestore preview.
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uniqalbi_design_system/design_system.dart';
import 'package:uniqalbi_shared_models/shared_models.dart';

import '../services/admin_api.dart';
import '../utils/admin_page_logic.dart';
import '../widgets/content_targeting.dart';
import '../widgets/university_filter.dart';

class AnnouncementsPage extends ConsumerStatefulWidget {
  const AnnouncementsPage({super.key});

  @override
  ConsumerState<AnnouncementsPage> createState() => _AnnouncementsPageState();
}

class _AnnouncementsPageState extends ConsumerState<AnnouncementsPage> {
  final _search = TextEditingController();
  String _query = '';
  String? _universityId;
  String? _statusFilter;
  String? _busyId;

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Announcement _fromMap(Map<String, dynamic> raw, String id) => Announcement(
        id: id,
        title: '${raw['title'] ?? ''}',
        body: '${raw['body'] ?? ''}',
        universityIds: stringListFrom(raw['universityIds']),
        status: '${raw['status'] ?? 'draft'}',
        publishedAt: parseDate(raw['publishedAt']),
        expiresAt: parseDate(raw['expiresAt']),
        priority: (raw['priority'] as num?)?.toInt() ?? 0,
      );

  Future<void> _edit(DocumentSnapshot? doc) async {
    final raw = doc?.data() as Map<String, dynamic>? ?? const <String, dynamic>{};
    final id = doc?.id ?? '';
    final current = _fromMap(raw, id);
    final title = TextEditingController(text: current.title);
    final body = TextEditingController(text: current.body);
    final publishedAt = TextEditingController(
        text: current.publishedAt?.toUtc().toIso8601String() ?? '');
    final expiresAt = TextEditingController(
        text: current.expiresAt?.toUtc().toIso8601String() ?? '');
    final priority = TextEditingController(text: '${current.priority}');
    String status = current.status;
    List<String> universityIds = List<String>.from(current.universityIds);
    String? dialogError;
    bool saving = false;
    final formKey = GlobalKey<FormState>();

    final saved = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) => StatefulBuilder(
        builder: (dialogContext, setDialogState) => AlertDialog(
          title: Text(doc == null ? 'New announcement' : 'Edit announcement'),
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
                      controller: title,
                      enabled: !saving,
                      decoration: const InputDecoration(labelText: 'Title'),
                      validator: (v) => (v == null || v.trim().isEmpty) ? 'Required' : null,
                    ),
                    const SizedBox(height: 12),
                    TextFormField(
                      controller: body,
                      enabled: !saving,
                      maxLines: 4,
                      decoration: const InputDecoration(labelText: 'Body'),
                      validator: (v) => (v == null || v.trim().isEmpty) ? 'Required' : null,
                    ),
                    const SizedBox(height: 12),
                    TextFormField(
                      controller: publishedAt,
                      enabled: !saving,
                      decoration: const InputDecoration(
                        labelText: 'Published at (ISO 8601, optional)',
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextFormField(
                      controller: expiresAt,
                      enabled: !saving,
                      decoration: const InputDecoration(
                        labelText: 'Expires at (ISO 8601, optional)',
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextFormField(
                      controller: priority,
                      enabled: !saving,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(labelText: 'Priority'),
                    ),
                    const SizedBox(height: 12),
                    DropdownButtonFormField<String>(
                      value: status,
                      decoration: const InputDecoration(labelText: 'Status'),
                      items: const ['draft', 'published']
                          .map((s) => DropdownMenuItem(value: s, child: Text(s)))
                          .toList(),
                      onChanged: saving ? null : (value) => setDialogState(() => status = value ?? 'draft'),
                    ),
                    const SizedBox(height: 16),
                    UniversityTargetingField(
                      selected: universityIds,
                      enabled: !saving,
                      onChanged: (value) => setDialogState(() => universityIds = value),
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
                      setDialogState(() => saving = true);
                      final published = DateTime.tryParse(publishedAt.text.trim());
                      final expiry = DateTime.tryParse(expiresAt.text.trim());
                      final payload = <String, dynamic>{
                        'title': title.text.trim(),
                        'body': body.text.trim(),
                        'universityIds': universityIds,
                        'status': status,
                        'priority': int.tryParse(priority.text.trim()) ?? 0,
                        if (published != null) 'publishedAt': published.toUtc().toIso8601String(),
                        if (expiry != null) 'expiresAt': expiry.toUtc().toIso8601String(),
                      };
                      try {
                        final api = ref.read(adminApiProvider);
                        if (doc == null) {
                          await api.createAnnouncement(payload);
                        } else {
                          await api.updateAnnouncement(doc.id, payload);
                        }
                        if (dialogContext.mounted) Navigator.pop(dialogContext, true);
                      } catch (e) {
                        if (dialogContext.mounted) {
                          setDialogState(() {
                            saving = false;
                            dialogError = 'Could not save announcement: ${describeError(e)}';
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
    for (final controller in [title, body, publishedAt, expiresAt, priority]) {
      controller.dispose();
    }
    if (saved == true && mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('Announcement saved')));
    }
  }

  Future<void> _setStatus(DocumentSnapshot doc, String status) async {
    if (_busyId != null) return;
    final raw = doc.data() as Map<String, dynamic>? ?? const <String, dynamic>{};
    final label = '${raw['title'] ?? doc.id}';
    setState(() => _busyId = doc.id);
    try {
      await ref.read(adminApiProvider).updateAnnouncement(doc.id, <String, dynamic>{
        'status': status,
        if (status == 'published')
          'publishedAt': DateTime.now().toUtc().toIso8601String(),
      });
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('$label set to $status')),
        );
      }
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

  Future<void> _delete(DocumentSnapshot doc) async {
    final raw = doc.data() as Map<String, dynamic>? ?? const <String, dynamic>{};
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Delete "${raw['title'] ?? doc.id}"?'),
        content: const Text('This removes the announcement and is recorded in the audit log.'),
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
    if (confirmed != true || _busyId != null || !mounted) return;
    setState(() => _busyId = doc.id);
    try {
      await ref.read(adminApiProvider).deleteAnnouncement(doc.id);
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('Announcement deleted')));
      }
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
              const Text('Announcements',
                  style: TextStyle(fontSize: 24, fontWeight: FontWeight.w700)),
              ElevatedButton.icon(
                onPressed: _busyId == null ? () => _edit(null) : null,
                icon: const Icon(Icons.add),
                label: const Text('New announcement'),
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
                  width: constraints.maxWidth < 720 ? double.maxFinite : 300,
                  child: TextField(
                    controller: _search,
                    onChanged: (value) => setState(() => _query = value.trim()),
                    decoration: const InputDecoration(
                      labelText: 'Search announcements',
                      prefixIcon: Icon(Icons.search),
                      isDense: true,
                    ),
                  ),
                ),
                SizedBox(
                  width: constraints.maxWidth < 720 ? double.maxFinite : 220,
                  child: UniversityFilter(
                    value: _universityId,
                    onChanged: (value) => setState(() => _universityId = value),
                  ),
                ),
                SizedBox(
                  width: 150,
                  child: DropdownButtonFormField<String?>(
                    value: _statusFilter,
                    isDense: true,
                    decoration: const InputDecoration(labelText: 'Status', isDense: true),
                    items: const [
                      DropdownMenuItem<String?>(value: null, child: Text('All')),
                      DropdownMenuItem<String?>(value: 'draft', child: Text('Draft')),
                      DropdownMenuItem<String?>(value: 'published', child: Text('Published')),
                    ],
                    onChanged: (value) => setState(() => _statusFilter = value),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          Expanded(
            child: StreamBuilder<QuerySnapshot>(
              stream: FirebaseFirestore.instance.collection('announcements').snapshots(),
              builder: (context, snapshot) {
                if (snapshot.connectionState == ConnectionState.waiting) {
                  return const LoadingState();
                }
                if (snapshot.hasError) {
                  return ErrorState(
                    message: 'Could not preview announcements: ${snapshot.error}',
                    onRetry: () => setState(() {}),
                  );
                }
                final docs = snapshot.data?.docs ?? const <QueryDocumentSnapshot>[];
                final items = docs
                    .map((doc) => Map<String, dynamic>.from(
                        (doc.data() as Map<String, dynamic>? ?? const <String, dynamic>{})..['id'] = doc.id))
                    .toList();
                final visible = filterAdminDocuments(
                  documents: items,
                  query: _query,
                  universityId: _universityId,
                  status: _statusFilter,
                  searchKeys: const ['title', 'body', 'id'],
                );
                if (visible.isEmpty) {
                  return EmptyState(
                    title: _query.isEmpty && _universityId == null && _statusFilter == null
                        ? 'No announcements yet'
                        : 'No announcements match the current filters',
                    subtitle: 'Drafts and published announcements appear here in real time.',
                    icon: Icons.campaign_outlined,
                  );
                }
                return ListView.separated(
                  itemCount: visible.length,
                  separatorBuilder: (_, __) => const SizedBox(height: 8),
                  itemBuilder: (_, i) {
                    final item = visible[i];
                    final id = '${item['id'] ?? ''}';
                    final announcement = _fromMap(item, id);
                    final status = announcement.status;
                    final doc = docForId(docs, id);
                    final busy = _busyId == id;
                    return GlassCard(
                      child: ListTile(
                        leading: const Icon(Icons.campaign, color: Color(0xFFFF6B00)),
                        title: Text(announcement.title.isEmpty ? id : announcement.title),
                        subtitle: Text(
                          '$status • Priority ${announcement.priority} • '
                          '${announcement.universityIds.isEmpty ? 'All universities' : '${announcement.universityIds.length} targeted'} • '
                          'Expires ${displayDate(announcement.expiresAt)}',
                        ),
                        trailing: busy
                            ? const SizedBox(
                                width: 20,
                                height: 20,
                                child: CircularProgressIndicator(strokeWidth: 2),
                              )
                            : Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  TextButton(
                                    onPressed: doc == null
                                        ? null
                                        : () => _setStatus(
                                              doc,
                                              status == 'published' ? 'draft' : 'published',
                                            ),
                                    child: Text(status == 'published' ? 'Unpublish' : 'Publish'),
                                  ),
                                  IconButton(
                                    tooltip: 'Edit',
                                    icon: const Icon(Icons.edit_outlined),
                                    onPressed: doc == null ? null : () => _edit(doc),
                                  ),
                                  IconButton(
                                    tooltip: 'Delete',
                                    icon: const Icon(Icons.delete_outline),
                                    onPressed: doc == null ? null : () => _delete(doc),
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

QueryDocumentSnapshot? docForId(List<QueryDocumentSnapshot> docs, String id) {
  for (final doc in docs) {
    if (doc.id == id) return doc;
  }
  return null;
}
