import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uniqalbi_design_system/design_system.dart';
import '../../services/community_service.dart';

class CommunityFeedScreen extends ConsumerStatefulWidget {
  const CommunityFeedScreen({super.key});
  @override
  ConsumerState<CommunityFeedScreen> createState() => _CommunityFeedScreenState();
}

class _CommunityFeedScreenState extends ConsumerState<CommunityFeedScreen> {
  final _postCtrl = TextEditingController();
  bool _posting = false;

  @override
  Widget build(BuildContext context) {
    final svc = ref.watch(communityServiceProvider);
    return Scaffold(
      appBar: const GlassAppBar(title: 'Community'),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(12),
            child: Row(children: [
              Expanded(child: TextField(controller: _postCtrl, decoration: const InputDecoration(hintText: 'Share something...', border: OutlineInputBorder()))),
              const SizedBox(width: 8),
              ElevatedButton(
                onPressed: _posting ? null : () async {
                  if (_postCtrl.text.trim().isEmpty) return;
                  setState(() => _posting = true);
                  try {
                    await svc.createPost({'content': _postCtrl.text.trim(), 'scope': 'global'});
                    _postCtrl.clear();
                    setState(() {});
                  } catch (e) {
                    if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Failed: $e')));
                  } finally {
                    if (mounted) setState(() => _posting = false);
                  }
                },
                child: _posting ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2)) : const Text('Post'),
              ),
            ]),
          ),
          Expanded(
            child: FutureBuilder<List<Map<String, dynamic>>>(
              future: svc.getFeed(),
              builder: (ctx, snap) {
                if (snap.connectionState == ConnectionState.waiting) return const LoadingState();
                if (snap.hasError) return ErrorState(message: '${snap.error}');
                final items = snap.data ?? [];
                if (items.isEmpty) return const EmptyState(title: 'No posts yet', subtitle: 'Be the first to share something', icon: Icons.forum_outlined);
                return ListView.builder(
                  padding: const EdgeInsets.all(16),
                  itemCount: items.length,
                  itemBuilder: (_, i) {
                    final p = items[i];
                    return GlassCard(child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(p['content'] ?? '', style: const TextStyle(fontSize: 15)),
                        const SizedBox(height: 8),
                        Row(children: [
                          IconButton(icon: const Icon(Icons.favorite_border, size: 18), onPressed: () => svc.likePost(p['id'])),
                          Text('${p['likeCount'] ?? 0}'),
                          const SizedBox(width: 16),
                          IconButton(icon: const Icon(Icons.comment_outlined, size: 18), onPressed: () {}),
                          Text('${p['commentCount'] ?? 0}'),
                          const Spacer(),
                          IconButton(icon: const Icon(Icons.flag_outlined, size: 18), onPressed: () => svc.report('post', p['id'], 'inappropriate')),
                        ]),
                      ],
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
