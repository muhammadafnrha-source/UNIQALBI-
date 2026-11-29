// Expanded moderation console: reports, posts, comments, UniqSnap and account deletion requests.
// Assignments, notes and resolutions are written only through audited Worker
// endpoints. Firestore is used for live public reads elsewhere, not writes.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uniqalbi_design_system/design_system.dart';

import '../services/admin_api.dart';
import '../utils/admin_page_logic.dart';
import '../widgets/university_filter.dart';

class ModerationPage extends ConsumerStatefulWidget {
  const ModerationPage({super.key});

  @override
  ConsumerState<ModerationPage> createState() => _ModerationPageState();
}

class _ModerationPageState extends ConsumerState<ModerationPage> {
  static const _queues = <String>['reports', 'posts', 'comments', 'uniqsnap', 'deletions'];
  static const _statuses = <String>[
    'pending',
    'escalated',
    'flagged',
    'reported',
    'actioned',
    'dismissed',
    'resolved',
    'hidden',
    'restricted',
    'removed',
    'all',
  ];

  String _queue = 'reports';
  String _statusFilter = 'pending';
  String _query = '';
  String? _universityId;
  List<Map<String, dynamic>> _items = const [];
  String? _selectedId;
  bool _loading = true;
  String? _error;
  String? _busyId;

  final _search = TextEditingController();
  final _assignee = TextEditingController();
  final _notes = TextEditingController();
  String _detailStatus = 'pending';

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _search.dispose();
    _assignee.dispose();
    _notes.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final items = await ref.read(adminApiProvider).moderationQueue(
            _queue,
            status: _statusFilter,
            universityId: _universityId,
          );
      if (!mounted) return;
      setState(() {
        _items = items;
        if (!items.any((item) => '${item['id']}' == _selectedId)) {
          _selectedId = items.isEmpty ? null : '${items.first['id']}';
        }
        _syncDetail();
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

  Map<String, dynamic>? get _selected {
    if (_selectedId == null) return null;
    for (final item in _items) {
      if ('${item['id']}' == _selectedId) return item;
    }
    return null;
  }

  void _syncDetail() {
    final item = _selected;
    _assignee.text = item == null ? '' : '${item['assignedTo'] ?? item['assignee'] ?? ''}';
    _notes.text = item == null ? '' : '${item['notes'] ?? ''}';
    _detailStatus = item == null
        ? 'pending'
        : (moderationStatuses.contains('${item['status']}') ? '${item['status']}' : 'pending');
  }

  Future<void> _resolve(
    String status, {
    Map<String, dynamic> extra = const <String, dynamic>{},
    bool busyAlreadySet = false,
  }) async {
    final item = _selected;
    if (item == null) return;
    if (!busyAlreadySet && _busyId != null) return;
    final id = '${item['id'] ?? ''}';
    if (id.isEmpty) return;
    if (!busyAlreadySet) setState(() => _busyId = id);
    try {
      await ref.read(adminApiProvider).resolveModeration(_queue, id, <String, dynamic>{
        'status': status,
        'assignedTo': _assignee.text.trim(),
        'notes': _notes.text.trim(),
        'reviewedAt': DateTime.now().toUtc().toIso8601String(),
        ...extra,
      });
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Resolution saved: ${labelFor(status)}')),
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
      if (!busyAlreadySet && mounted) setState(() => _busyId = null);
    }
  }

  Future<void> _removePost() async {
    final item = _selected;
    if (item == null || _busyId != null) return;
    final targetId = '${item['targetId'] ?? item['id'] ?? ''}';
    if (targetId.isEmpty) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Remove reported post?'),
        content: const Text('The post will be removed through the audited Worker endpoint.'),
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
    if (confirmed != true || !mounted) return;
    setState(() => _busyId = targetId);
    try {
      await ref.read(adminApiProvider).removeCommunityPost(targetId);
      await _resolve('actioned', busyAlreadySet: true);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not remove post: ${describeError(e)}')),
        );
      }
    } finally {
      if (mounted) setState(() => _busyId = null);
    }
  }

  Future<void> _moderateSnap(String action) async {
    final item = _selected;
    if (item == null || _busyId != null) return;
    final snapId = '${item['snapId'] ?? item['targetId'] ?? item['id'] ?? ''}';
    if (snapId.isEmpty) return;
    setState(() => _busyId = snapId);
    try {
      await ref.read(adminApiProvider).moderateUniqSnap(snapId, action);
      await _resolve(
        action == 'hide' ? 'hidden' : action == 'restrict' ? 'restricted' : 'removed',
        busyAlreadySet: true,
      );
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not $action snap: ${describeError(e)}')),
        );
      }
    } finally {
      if (mounted) setState(() => _busyId = null);
    }
  }

  void _select(Map<String, dynamic> item) {
    setState(() {
      _selectedId = '${item['id']}';
      _syncDetail();
    });
  }

  @override
  Widget build(BuildContext context) {
    final visible = filterAdminDocuments(
      documents: _items,
      query: _query,
      universityId: _universityId,
      searchKeys: const ['id', 'reason', 'content', 'body', 'targetId', 'reporterId', 'senderId'],
    );

    final list = _loading
        ? const LoadingState()
        : _error != null
            ? ErrorState(message: 'Could not load $_queue queue: $_error', onRetry: _load)
            : visible.isEmpty
                ? EmptyState(
                    title: 'Queue is clear',
                    subtitle: 'No $_queue match the current filters.',
                    icon: Icons.verified_user_outlined,
                  )
                : ListView.separated(
                    itemCount: visible.length,
                    separatorBuilder: (_, __) => const SizedBox(height: 8),
                    itemBuilder: (_, i) {
                      final item = visible[i];
                      final id = '${item['id'] ?? ''}';
                      final selected = id == _selectedId;
                      return GlassCard(
                        child: ListTile(
                          selected: selected,
                          onTap: () => _select(item),
                          leading: const Icon(Icons.flag_outlined, color: Color(0xFFFF6B00)),
                          title: Text(
                            '${item['reason'] ?? item['content'] ?? item['body'] ?? id}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          subtitle: Text(
                            '${item['status'] ?? 'pending'} • ${item['targetType'] ?? _queue} • '
                            '${item['universityId'] ?? 'all universities'}',
                          ),
                          trailing: _busyId == id
                              ? const SizedBox(
                                  width: 20,
                                  height: 20,
                                  child: CircularProgressIndicator(strokeWidth: 2),
                                )
                              : const Icon(Icons.chevron_right),
                        ),
                      );
                    },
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
              const Text('Moderation', style: TextStyle(fontSize: 24, fontWeight: FontWeight.w700)),
              SizedBox(
                width: 180,
                child: DropdownButtonFormField<String>(
                  value: _queue,
                  isDense: true,
                  decoration: const InputDecoration(labelText: 'Queue', isDense: true),
                  items: _queues
                      .map((q) => DropdownMenuItem<String>(value: q, child: Text(labelFor(q))))
                      .toList(),
                  onChanged: (value) {
                    if (value == null || value == _queue) return;
                    setState(() {
                      _queue = value;
                      _selectedId = null;
                      _statusFilter = 'pending';
                    });
                    _load();
                  },
                ),
              ),
              SizedBox(
                width: 160,
                child: DropdownButtonFormField<String>(
                  value: _statusFilter,
                  isDense: true,
                  decoration: const InputDecoration(labelText: 'Status', isDense: true),
                  items: _statuses
                      .map((s) => DropdownMenuItem<String>(value: s, child: Text(labelFor(s))))
                      .toList(),
                  onChanged: (value) {
                    if (value == null || value == _statusFilter) return;
                    setState(() => _statusFilter = value);
                    _load();
                  },
                ),
              ),
              SizedBox(
                width: 220,
                child: UniversityFilter(
                  value: _universityId,
                  onChanged: (value) {
                    setState(() => _universityId = value);
                    _load();
                  },
                ),
              ),
              IconButton(tooltip: 'Refresh', onPressed: _load, icon: const Icon(Icons.refresh)),
            ],
          ),
          const SizedBox(height: 8),
          SizedBox(
            width: 320,
            child: TextField(
              controller: _search,
              onChanged: (value) => setState(() => _query = value.trim()),
              decoration: const InputDecoration(
                labelText: 'Search queue',
                prefixIcon: Icon(Icons.search),
                isDense: true,
              ),
            ),
          ),
          const SizedBox(height: 16),
          Expanded(
            child: LayoutBuilder(
              builder: (context, constraints) {
                if (constraints.maxWidth < 1000) {
                  return Column(
                    children: [
                      Expanded(child: list),
                      if (_selected != null)
                        SizedBox(
                          height: 320,
                          child: ModerationDetail(
                            item: _selected!,
                            assignee: _assignee,
                            notes: _notes,
                            status: _detailStatus,
                            busy: _busyId != null,
                            onStatusChanged: (value) => setState(() => _detailStatus = value ?? 'pending'),
                            onSave: () => _resolve(_detailStatus),
                            onRemovePost: _queue == 'reports' ? _removePost : null,
                            onSnapAction: _queue == 'uniqsnap' ? _moderateSnap : null,
                          ),
                        ),
                    ],
                  );
                }
                return Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Expanded(child: list),
                    const SizedBox(width: 16),
                    SizedBox(
                      width: 380,
                      child: _selected == null
                          ? const EmptyState(
                              title: 'Select an item',
                              subtitle: 'Choose a queue item to review its details.',
                              icon: Icons.article_outlined,
                            )
                          : ModerationDetail(
                              item: _selected!,
                              assignee: _assignee,
                              notes: _notes,
                              status: _detailStatus,
                              busy: _busyId != null,
                              onStatusChanged: (value) => setState(() => _detailStatus = value ?? 'pending'),
                              onSave: () => _resolve(_detailStatus),
                              onRemovePost: _queue == 'reports' ? _removePost : null,
                              onSnapAction: _queue == 'uniqsnap' ? _moderateSnap : null,
                            ),
                    ),
                  ],
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

class ModerationDetail extends StatelessWidget {
  final Map<String, dynamic> item;
  final TextEditingController assignee;
  final TextEditingController notes;
  final String status;
  final bool busy;
  final ValueChanged<String?> onStatusChanged;
  final VoidCallback onSave;
  final VoidCallback? onRemovePost;
  final ValueChanged<String>? onSnapAction;

  const ModerationDetail({
    super.key,
    required this.item,
    required this.assignee,
    required this.notes,
    required this.status,
    required this.busy,
    required this.onStatusChanged,
    required this.onSave,
    this.onRemovePost,
    this.onSnapAction,
  });

  @override
  Widget build(BuildContext context) {
    final fields = <String>[
      'targetId',
      'targetType',
      'reporterId',
      'senderId',
      'recipientId',
      'reason',
      'content',
      'body',
      'universityId',
      'createdAt',
    ];
    return GlassCard(
      child: SingleChildScrollView(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Item ${shortId('${item['id'] ?? ''}')}',
                style: Theme.of(context).textTheme.titleLarge,
              ),
              const SizedBox(height: 8),
              ...fields
                  .where((key) => item[key] != null && '${item[key]}'.isNotEmpty)
                  .map(
                    (key) => Padding(
                      padding: const EdgeInsets.only(bottom: 4),
                      child: Text(
                        '${labelFor(key)}: ${displayDate(item[key])}',
                        style: const TextStyle(fontSize: 12),
                      ),
                    ),
                  ),
              const SizedBox(height: 12),
              TextField(
                controller: assignee,
                enabled: !busy,
                decoration: const InputDecoration(
                  labelText: 'Assignee (uid)',
                  isDense: true,
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: notes,
                enabled: !busy,
                maxLines: 3,
                decoration: const InputDecoration(
                  labelText: 'Review notes',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(
                value: moderationStatuses.contains(status) ? status : 'pending',
                decoration: const InputDecoration(labelText: 'Resolution', isDense: true),
                items: moderationStatuses
                    .map((s) => DropdownMenuItem<String>(value: s, child: Text(labelFor(s))))
                    .toList(),
                onChanged: busy ? null : onStatusChanged,
              ),
              const SizedBox(height: 12),
              FilledButton.icon(
                onPressed: busy ? null : onSave,
                icon: const Icon(Icons.save_outlined),
                label: const Text('Save resolution'),
              ),
              if (onRemovePost != null) ...[
                const SizedBox(height: 8),
                OutlinedButton.icon(
                  onPressed: busy ? null : onRemovePost,
                  icon: const Icon(Icons.delete_outline),
                  label: const Text('Remove reported post'),
                ),
              ],
              if (onSnapAction != null) ...[
                const SizedBox(height: 12),
                const Text('UniqSnap actions', style: TextStyle(fontWeight: FontWeight.w600)),
                Wrap(
                  spacing: 8,
                  children: [
                    for (final action in ['hide', 'restrict', 'remove'])
                      OutlinedButton(
                        onPressed: busy ? null : () => onSnapAction!(action),
                        child: Text(labelFor(action)),
                      ),
                  ],
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  static String shortId(String id) => id.length > 8 ? id.substring(0, 8) : id;
}
