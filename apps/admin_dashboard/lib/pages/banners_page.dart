// Banner management: signed R2 uploads + audited Worker CRUD, with live
// Firestore preview of the public `banners` collection.
import 'dart:typed_data';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uniqalbi_design_system/design_system.dart';
import 'package:uniqalbi_shared_models/shared_models.dart';

import '../services/admin_api.dart';
import '../utils/admin_page_logic.dart';
import '../utils/file_picker.dart';
import '../widgets/content_targeting.dart';
import '../widgets/university_filter.dart';

class BannersPage extends ConsumerStatefulWidget {
  const BannersPage({super.key});

  @override
  ConsumerState<BannersPage> createState() => _BannersPageState();
}

class _BannersPageState extends ConsumerState<BannersPage> {
  final _search = TextEditingController();
  String _query = '';
  String? _universityId;
  String? _busyId;

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> _edit(DocumentSnapshot? doc) async {
    final raw = doc?.data() as Map<String, dynamic>? ?? const <String, dynamic>{};
    final id = doc?.id ?? '';
    final current = BannerItem(
      id: id,
      title: '${raw['title'] ?? ''}',
      subtitle: '${raw['subtitle'] ?? ''}',
      imageUrl: '${raw['imageUrl'] ?? ''}',
      actionRoute: '${raw['actionRoute'] ?? ''}',
      universityIds: stringListFrom(raw['universityIds']),
      status: '${raw['status'] ?? 'active'}',
      order: (raw['order'] as num?)?.toInt() ?? 0,
    );

    final title = TextEditingController(text: current.title);
    final subtitle = TextEditingController(text: current.subtitle);
    final actionRoute = TextEditingController(text: current.actionRoute);
    final imageUrl = TextEditingController(text: current.imageUrl);
    final order = TextEditingController(text: '$current.order');
    String status = current.status;
    List<String> universityIds = List<String>.from(current.universityIds);
    final initialImageKey = '${raw['imageKey'] ?? bannerKeyFromUrl(current.imageUrl) ?? ''}';
    String? imageKey = initialImageKey.isEmpty ? null : initialImageKey;
    String? dialogError;
    bool uploading = false;
    double? uploadProgress;
    bool saving = false;
    final formKey = GlobalKey<FormState>();

    Future<void> uploadImage(void Function(void Function()) setDialogState) async {
      if (uploading) return;
      setDialogState(() {
        uploading = true;
        uploadProgress = 0;
        dialogError = null;
      });
      try {
        final picked = await pickImage();
        if (picked == null) {
          if (!context.mounted) return;
          setDialogState(() {
            uploading = false;
            uploadProgress = null;
          });
          return;
        }
        const maxBytes = 10 * 1024 * 1024;
        if (picked.sizeBytes > maxBytes) {
          setDialogState(() {
            uploading = false;
            uploadProgress = null;
            dialogError = 'Images must be 10 MB or smaller.';
          });
          return;
        }
        final uid = FirebaseAuth.instance.currentUser?.uid ?? 'anonymous';
        final api = ref.read(adminApiProvider);
        final ticket = await api.requestBannerUpload(
          uid: uid,
          contentType: picked.contentType,
          sizeBytes: picked.sizeBytes,
        );
        await api.uploadBytes(
          uploadUrl: ticket.uploadUrl,
          bytes: Uint8List.fromList(picked.bytes),
          contentType: picked.contentType,
          onSendProgress: (sent, total) {
            if (!context.mounted) return;
            setDialogState(() => uploadProgress = total > 0 ? sent / total : null);
          },
        );
        if (!context.mounted) return;
        setDialogState(() {
          imageUrl.text = ticket.publicUrl;
          imageKey = ticket.key;
          uploading = false;
          uploadProgress = null;
        });
      } catch (e) {
        if (!context.mounted) return;
        setDialogState(() {
          uploading = false;
          uploadProgress = null;
          dialogError = 'Upload failed: ${describeError(e)}';
        });
      }
    }

    final saved = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) => StatefulBuilder(
        builder: (dialogContext, setDialogState) => AlertDialog(
          title: Text(doc == null ? 'Add banner' : 'Edit banner'),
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
                      controller: subtitle,
                      enabled: !saving,
                      decoration: const InputDecoration(labelText: 'Subtitle'),
                    ),
                    const SizedBox(height: 12),
                    TextFormField(
                      controller: actionRoute,
                      enabled: !saving,
                      decoration: const InputDecoration(labelText: 'Action route'),
                    ),
                    const SizedBox(height: 12),
                    TextFormField(
                      controller: order,
                      enabled: !saving,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(labelText: 'Order'),
                      validator: (v) => (v != null && v.trim().isNotEmpty && int.tryParse(v.trim()) == null)
                          ? 'Enter a whole number'
                          : null,
                    ),
                    const SizedBox(height: 12),
                    DropdownButtonFormField<String>(
                      value: status,
                      decoration: const InputDecoration(labelText: 'Status'),
                      items: const ['active', 'inactive']
                          .map((s) => DropdownMenuItem(value: s, child: Text(s)))
                          .toList(),
                      onChanged: saving
                          ? null
                          : (value) => setDialogState(() => status = value ?? 'active'),
                    ),
                    const SizedBox(height: 16),
                    UniversityTargetingField(
                      selected: universityIds,
                      enabled: !saving,
                      onChanged: (value) => setDialogState(() => universityIds = value),
                    ),
                    const SizedBox(height: 16),
                    TextFormField(
                      controller: imageUrl,
                      enabled: !saving && !uploading,
                      decoration: const InputDecoration(
                        labelText: 'Image URL',
                        helperText: 'Uploaded through /api/storage/upload-auth',
                      ),
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        OutlinedButton.icon(
                          onPressed: saving || uploading ? null : () => uploadImage(setDialogState),
                          icon: uploading
                              ? const SizedBox(
                                  width: 14,
                                  height: 14,
                                  child: CircularProgressIndicator(strokeWidth: 2),
                                )
                              : const Icon(Icons.upload_file),
                          label: Text(imageUrl.text.isEmpty ? 'Upload image' : 'Replace image'),
                        ),
                        const SizedBox(width: 8),
                        TextButton.icon(
                          onPressed: saving || uploading || imageUrl.text.isEmpty
                              ? null
                              : () => setDialogState(() {
                                    imageUrl.clear();
                                    imageKey = null;
                                  }),
                          icon: const Icon(Icons.delete_outline),
                          label: const Text('Remove image'),
                        ),
                      ],
                    ),
                    if (uploading && uploadProgress != null) ...[
                      const SizedBox(height: 8),
                      LinearProgressIndicator(value: uploadProgress),
                    ],
                    if (imageUrl.text.isNotEmpty) ...[
                      const SizedBox(height: 8),
                      SizedBox(
                        height: 120,
                        width: double.infinity,
                        child: Image.network(
                          imageUrl.text,
                          fit: BoxFit.cover,
                          errorBuilder: (_, __, ___) => const Center(
                            child: Text('Preview unavailable'),
                          ),
                        ),
                      ),
                    ],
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
              onPressed: saving || uploading
                  ? null
                  : () async {
                      if (!formKey.currentState!.validate()) return;
                      setDialogState(() => saving = true);
                      final item = BannerItem(
                        id: id,
                        title: title.text.trim(),
                        subtitle: subtitle.text.trim(),
                        imageUrl: imageUrl.text.trim(),
                        actionRoute: actionRoute.text.trim(),
                        universityIds: universityIds,
                        status: status,
                        order: int.tryParse(order.text.trim()) ?? 0,
                      );
                      final payload = item.toJson()
                        ..remove('id')
                        ..remove('createdAt')
                        ..remove('updatedAt');
                      try {
                        final api = ref.read(adminApiProvider);
                        if (doc == null) {
                          await api.createBanner(payload);
                        } else {
                          await api.updateBanner(doc.id, payload);
                        }
                        final previousKey = '${raw['imageKey'] ?? bannerKeyFromUrl(current.imageUrl) ?? ''}';
                        final nextKey = imageKey;
                        if (previousKey.isNotEmpty && previousKey != nextKey) {
                          await api.removePublicAsset(previousKey);
                        }
                        if (dialogContext.mounted) Navigator.pop(dialogContext, true);
                      } catch (e) {
                        if (dialogContext.mounted) {
                          setDialogState(() {
                            saving = false;
                            dialogError = 'Could not save banner: ${describeError(e)}';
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

    for (final controller in [title, subtitle, actionRoute, imageUrl, order]) {
      controller.dispose();
    }
    if (saved == true && mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('Banner saved')));
    }
  }

  Future<void> _delete(DocumentSnapshot doc) async {
    final data = doc.data() as Map<String, dynamic>? ?? const <String, dynamic>{};
    final label = '${data['title'] ?? doc.id}';
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Remove "$label"?'),
        content: const Text('The banner and its public image will be removed. This is audited.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: FilledButton.styleFrom(backgroundColor: Colors.redAccent),
            child: const Text('Remove'),
          ),
        ],
      ),
    );
    if (confirmed != true || _busyId != null || !mounted) return;
    setState(() => _busyId = doc.id);
    try {
      final api = ref.read(adminApiProvider);
      await api.deleteBanner(doc.id);
      final key = '${data['imageKey'] ?? bannerKeyFromUrl('${data['imageUrl'] ?? ''}') ?? ''}';
      if (key.isNotEmpty) await api.removePublicAsset(key);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Banner removed')));
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Remove failed: ${describeError(e)}')),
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
              const Text('Banners', style: TextStyle(fontSize: 24, fontWeight: FontWeight.w700)),
              ElevatedButton.icon(
                onPressed: _busyId == null ? () => _edit(null) : null,
                icon: const Icon(Icons.add),
                label: const Text('Add banner'),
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
                  width: constraints.maxWidth < 720 ? double.maxFinite : 320,
                  child: TextField(
                    controller: _search,
                    onChanged: (value) => setState(() => _query = value.trim()),
                    decoration: const InputDecoration(
                      labelText: 'Search banners',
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
              ],
            ),
          ),
          const SizedBox(height: 16),
          Expanded(
            child: StreamBuilder<QuerySnapshot>(
              stream: FirebaseFirestore.instance.collection('banners').snapshots(),
              builder: (context, snapshot) {
                if (snapshot.connectionState == ConnectionState.waiting) {
                  return const LoadingState();
                }
                if (snapshot.hasError) {
                  return ErrorState(
                    message: 'Could not preview banners: ${snapshot.error}',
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
                  searchKeys: const ['title', 'subtitle', 'actionRoute', 'id'],
                );
                if (visible.isEmpty) {
                  return EmptyState(
                    title: _query.isEmpty && _universityId == null
                        ? 'No banners yet'
                        : 'No banners match the current filters',
                    subtitle: 'Create a banner to show it to students in real time.',
                    icon: Icons.view_carousel_outlined,
                  );
                }
                return ListView.separated(
                  itemCount: visible.length,
                  separatorBuilder: (_, __) => const SizedBox(height: 8),
                  itemBuilder: (_, i) {
                    final item = visible[i];
                    final id = '${item['id'] ?? ''}';
                    final imageUrl = '${item['imageUrl'] ?? ''}';
                    final status = '${item['status'] ?? 'active'}';
                    final targets = stringListFrom(item['universityIds']);
                    final busy = _busyId == id;
                    return GlassCard(
                      child: ListTile(
                        leading: SizedBox(
                          width: 64,
                          height: 48,
                          child: imageUrl.isEmpty
                              ? const Icon(Icons.image_outlined)
                              : ClipRRect(
                                  borderRadius: BorderRadius.circular(6),
                                  child: Image.network(
                                    imageUrl,
                                    fit: BoxFit.cover,
                                    errorBuilder: (_, __, ___) =>
                                        const Icon(Icons.broken_image_outlined),
                                  ),
                                ),
                        ),
                        title: Text('${item['title'] ?? id}'),
                        subtitle: Text(
                          '$status • Order ${item['order'] ?? 0} • ${targets.isEmpty ? 'All universities' : '${targets.length} targeted'}',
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
                                  IconButton(
                                    tooltip: 'Edit',
                                    icon: const Icon(Icons.edit_outlined),
                                    onPressed: () => _edit(docForId(docs, id)),
                                  ),
                                  IconButton(
                                    tooltip: 'Remove',
                                    icon: const Icon(Icons.delete_outline),
                                    onPressed: () {
                                      final doc = docForId(docs, id);
                                      if (doc != null) _delete(doc);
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

QueryDocumentSnapshot? docForId(List<QueryDocumentSnapshot> docs, String id) {
  for (final doc in docs) {
    if (doc.id == id) return doc;
  }
  return null;
}
