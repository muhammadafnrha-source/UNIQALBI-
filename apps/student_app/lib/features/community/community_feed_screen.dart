// Same-university realtime feed. Reads are Firestore snapshots; every write
// goes through the Worker so author/university/parent are validated server-side.
import 'dart:typed_data';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import 'package:uniqalbi_design_system/design_system.dart';

import '../../services/api_client_provider.dart';
import '../../services/community_service.dart';
import '../../services/realtime_providers.dart';
import '../../utils/app_helpers.dart';
import '../../utils/media_compressor.dart';
import '../university/university_providers.dart';

/// Display name stored with the post/comment by the Worker. Never fall back to
/// the author UID: a truncated ID is not a human label.
String communityAuthorName(Map<String, dynamic> item) {
  final raw = item['authorDisplayName'];
  if (raw is String && raw.trim().isNotEmpty) return raw.trim();
  return 'Student';
}

/// Optional profile photo stored with the post/comment.
String? communityAuthorPhotoUrl(Map<String, dynamic> item) {
  final raw = item['authorPhotoUrl'];
  return raw is String && raw.trim().isNotEmpty ? raw.trim() : null;
}

class CommunityFeedScreen extends ConsumerStatefulWidget {
  const CommunityFeedScreen({super.key});

  @override
  ConsumerState<CommunityFeedScreen> createState() => _CommunityFeedScreenState();
}

class _CommunityFeedScreenState extends ConsumerState<CommunityFeedScreen> {
  final _postCtrl = TextEditingController();
  final Set<String> _liked = <String>{};
  final Map<String, String> _reactions = <String, String>{};
  bool _posting = false;
  Uint8List? _imageBytes;
  String _imageMimeType = 'image/jpeg';
  double? _uploadProgress;

  @override
  void dispose() {
    _postCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final universityId = ref.watch(currentUserDocProvider).value?.data()?['universityId'] as String? ?? '';
    final posts = ref.watch(communityPostsStreamProvider(universityId));

    return Scaffold(
      appBar: const GlassAppBar(title: 'Community'),
      body: universityId.isEmpty
          ? const EmptyState(
              title: 'Select your university',
              subtitle: 'The community feed is limited to students at your university.',
              icon: Icons.school_outlined,
            )
          : Column(
              children: [
                Padding(
                  padding: const EdgeInsets.all(12),
                  child: Row(children: [
                    Expanded(child: TextField(
                      controller: _postCtrl,
                      maxLines: 2,
                      decoration: const InputDecoration(hintText: 'Share something...', border: OutlineInputBorder()),
                    )),
                    const SizedBox(width: 8),
                    _posting
                        ? const SizedBox(width: 24, height: 24, child: CircularProgressIndicator(strokeWidth: 2))
                        : ElevatedButton(onPressed: _createPost, child: const Text('Post')),
                  ]),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(12, 0, 12, 4),
                  child: Row(children: [
                    OutlinedButton.icon(
                      onPressed: _posting ? null : _pickImage,
                      icon: const Icon(Icons.add_photo_alternate_outlined),
                      label: const Text('Add image'),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: _uploadProgress != null
                          ? LinearProgressIndicator(value: _uploadProgress)
                          : Text(
                              _imageBytes == null
                                  ? 'Images are uploaded to the university bucket'
                                  : 'Image ready (${(_imageBytes!.length / 1024).toStringAsFixed(0)} KB)',
                              style: const TextStyle(fontSize: 11),
                              overflow: TextOverflow.ellipsis,
                            ),
                    ),
                  ]),
                ),
                Expanded(
                  child: posts.when(
                    loading: () => const LoadingState(),
                    error: (error, _) => ErrorState(
                      message: 'Could not load community posts: $error',
                      onRetry: () => ref.invalidate(communityPostsStreamProvider(universityId)),
                    ),
                    data: (items) {
                      if (items.isEmpty) {
                        return const EmptyState(
                          title: 'No posts yet',
                          subtitle: 'Be the first to share something with your campus.',
                          icon: Icons.forum_outlined,
                        );
                      }
                      return ListView.separated(
                        padding: const EdgeInsets.all(16),
                        itemCount: items.length,
                        separatorBuilder: (_, __) => const SizedBox(height: 10),
                        itemBuilder: (_, index) => _postCard(context, items[index]),
                      );
                    },
                  ),
                ),
              ],
            ),
    );
  }

  Widget _postCard(BuildContext context, Map<String, dynamic> post) {
    final id = '${post['id'] ?? ''}';
    final content = '${post['content'] ?? ''}';
    final author = communityAuthorName(post);
    final photoUrl = communityAuthorPhotoUrl(post);
    final likeCount = post['likeCount'];
    final liked = _liked.contains(id);
    final comments = ref.watch(communityCommentsStreamProvider(id));
    final commentCount = comments.value?.length;
    final reactions = ref.watch(communityReactionsStreamProvider(id));

    return GlassCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ListTile(
            leading: CircleAvatar(
              backgroundImage: photoUrl == null ? null : NetworkImage(photoUrl),
              child: photoUrl == null ? Text(author.substring(0, 1).toUpperCase()) : null,
            ),
            title: Text(author,
                style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Text(content, style: const TextStyle(fontSize: 15)),
          ),
          _mediaStrip(post),
          if (_reactions.containsKey(id))
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
              child: Text('You reacted: ${_reactions[id]}', style: const TextStyle(fontSize: 12)),
            ),
          if (reactions.value != null && reactions.value!.isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
              child: Text('${reactions.value!.length} reaction(s)', style: const TextStyle(fontSize: 12)),
            ),
          Row(
            children: [
              IconButton(
                tooltip: liked ? 'Unlike' : 'Like',
                icon: Icon(liked ? Icons.favorite : Icons.favorite_border,
                    size: 18, color: liked ? Colors.redAccent : null),
                onPressed: () => _toggleLike(id, liked),
              ),
              Text('${likeCount ?? 0}'),
              const SizedBox(width: 12),
              IconButton(
                tooltip: 'Comments',
                icon: const Icon(Icons.comment_outlined, size: 18),
                onPressed: () => _openComments(context, id),
              ),
              Text('${commentCount ?? post['commentCount'] ?? 0}'),
              const Spacer(),
              PopupMenuButton<String>(
                tooltip: 'Reactions & report',
                onSelected: (value) => _onMenu(id, value),
                itemBuilder: (_) => [
                  const PopupMenuItem(value: 'react_heart', child: Text('React ❤️')),
                  const PopupMenuItem(value: 'react_fire', child: Text('React 🔥')),
                  const PopupMenuItem(value: 'report', child: Text('Report post')),
                ],
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _mediaStrip(Map<String, dynamic> post) {
    final urls = mediaUrlsFrom(post['mediaUrls']);
    if (urls.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
      child: SizedBox(
        height: 140,
        child: ListView.separated(
          scrollDirection: Axis.horizontal,
          itemCount: urls.length,
          separatorBuilder: (_, __) => const SizedBox(width: 8),
          itemBuilder: (_, index) => ClipRRect(
            borderRadius: BorderRadius.circular(8),
            child: CachedNetworkImage(
              imageUrl: urls[index],
              width: 180,
              height: 140,
              fit: BoxFit.cover,
              placeholder: (_, __) => const Center(child: CircularProgressIndicator(strokeWidth: 2)),
              errorWidget: (_, __, ___) => Container(
                width: 180,
                height: 140,
                color: Colors.grey.shade200,
                child: const Icon(Icons.broken_image_outlined),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _pickImage() async {
    try {
      final picked = await ImagePicker().pickImage(source: ImageSource.gallery, imageQuality: 85);
      if (picked == null || !mounted) return;
      final rawBytes = await picked.readAsBytes();
      final fallbackMime = imageMimeForBytes(rawBytes, fallback: picked.mimeType ?? 'image/jpeg');
      final compressed = await mediaCompressor.compressImage(rawBytes, maxWidth: 1280, maxHeight: 1280);
      if (!mounted) return;
      setState(() {
        _imageBytes = compressed;
        _imageMimeType = imageMimeForBytes(compressed, fallback: fallbackMime);
      });
    } catch (e) {
      _showError('Could not attach image: $e');
    }
  }

  Future<void> _createPost() async {
    final content = _postCtrl.text.trim();
    final universityId = ref.read(currentUserDocProvider).value?.data()?['universityId'] as String? ?? '';
    if (content.isEmpty || universityId.isEmpty) {
      _showError('Write something and select your university before posting.');
      return;
    }
    final bytes = _imageBytes;
    final uid = bytes == null ? null : ref.read(authUidProvider).value;
    if (bytes != null && uid == null) {
      _showError('Sign in again to upload an image.');
      return;
    }
    if (mounted) {
      setState(() {
        _posting = true;
        _uploadProgress = bytes == null ? null : 0;
      });
    }
    try {
      String? publicUrl;
      if (bytes != null) {
        final mimeType = _imageMimeType;
        final key = communityUploadKey(universityId, uid!, extensionForMime(mimeType));
        final api = ref.read(apiClientProvider);
        final auth = await api.post('/api/storage/upload-auth', data: {
          'bucket': 'community',
          'key': key,
          'contentType': mimeType,
          'sizeBytes': bytes.length,
        });
        final payload = (auth.data as Map?)?['data'] as Map? ?? const {};
        final uploadUrl = uploadUrlFrom(payload) ?? '';
        if (uploadUrl.isEmpty) {
          throw StateError('Upload URL missing from upload-auth response');
        }
        try {
          await api.dio.put(
            uploadUrl,
            data: bytes,
            options: Options(contentType: mimeType, extra: const {'skipAuth': true}),
            onSendProgress: (sent, total) {
              if (mounted && total > 0) setState(() => _uploadProgress = sent / total);
            },
          );
        } on DioException catch (e) {
          throw StateError(
            'Image upload failed (${e.response?.statusCode ?? 0}): ${e.message ?? 'network error'}',
          );
        }
        // A signed URL must never be stored on the post: it expires.
        publicUrl = uploadPublicUrl(payload);
        if (publicUrl == null) {
          throw StateError('Worker did not return a public image URL');
        }
      }

      final result = await ref.read(communityServiceProvider).createPost(
            content: content,
            universityId: universityId,
            mediaUrls: publicUrl == null ? null : <String>[publicUrl],
          );
      _postCtrl.clear();
      if (mounted) setState(() => _imageBytes = null);
      ref.invalidate(communityPostsStreamProvider(universityId));
      if (result['queued'] == true) {
        _showError('Post saved offline; it will sync when you reconnect.');
      }
    } catch (e) {
      _showError('Could not post: $e');
    } finally {
      if (mounted) {
        setState(() {
          _posting = false;
          _uploadProgress = null;
        });
      }
    }
  }

  void _showError(String message) {
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _toggleLike(String id, bool liked) async {
    setState(() {
      if (liked) {
        _liked.remove(id);
      } else {
        _liked.add(id);
      }
    });
    try {
      await ref.read(communityServiceProvider).likePost(id);
    } catch (e) {
      if (mounted) {
        setState(() {
          if (liked) {
            _liked.add(id);
          } else {
            _liked.remove(id);
          }
        });
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Could not update like: $e')));
      }
    }
  }

  Future<void> _onMenu(String id, String value) async {
    if (value == 'report') {
      await _report('post', id);
      return;
    }
    final reaction = value.replaceFirst('react_', '');
    final already = _reactions[id] == reaction;
    setState(() {
      if (already) {
        _reactions.remove(id);
      } else {
        _reactions[id] = reaction;
      }
    });
    try {
      await ref.read(communityServiceProvider).react(id, reaction, active: !already);
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Could not save reaction: $e')));
    }
  }

  Future<void> _report(String targetType, String targetId) async {
    final reason = await showDialog<String>(
      context: context,
      builder: (dialogContext) => SimpleDialog(
        title: const Text('Why are you reporting this?'),
        children: [
          for (final option in reportReasons)
            SimpleDialogOption(
              onPressed: () => Navigator.pop(dialogContext, option),
              child: Text(option),
            ),
        ],
      ),
    );
    if (reason == null || !mounted) return;
    try {
      await ref.read(communityServiceProvider).report(targetType, targetId, reason);
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Report submitted')));
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Could not report: $e')));
    }
  }

  Future<void> _openComments(BuildContext context, String postId) async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (_) => CommentsSheet(postId: postId, onReport: (commentId) => _report('comment', commentId)),
    );
  }
}

class CommentsSheet extends ConsumerStatefulWidget {
  const CommentsSheet({super.key, required this.postId, required this.onReport});

  final String postId;
  final Future<void> Function(String commentId) onReport;

  @override
  ConsumerState<CommentsSheet> createState() => _CommentsSheetState();
}

class _CommentsSheetState extends ConsumerState<CommentsSheet> {
  final _controller = TextEditingController();
  bool _sending = false;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final comments = ref.watch(communityCommentsStreamProvider(widget.postId));
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
      child: SizedBox(
        height: MediaQuery.of(context).size.height * 0.7,
        child: Column(
          children: [
            const Padding(
              padding: EdgeInsets.all(12),
              child: Text('Comments', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
            ),
            Expanded(
              child: comments.when(
                loading: () => const LoadingState(),
                error: (error, _) => ErrorState(
                  message: 'Could not load comments: $error',
                  onRetry: () => ref.invalidate(communityCommentsStreamProvider(widget.postId)),
                ),
                data: (items) {
                  if (items.isEmpty) {
                    return const EmptyState(
                      title: 'No comments yet',
                      subtitle: 'Start the conversation.',
                      icon: Icons.comment_outlined,
                    );
                  }
                  return ListView.separated(
                    itemCount: items.length,
                    separatorBuilder: (_, __) => const Divider(height: 1),
                    itemBuilder: (_, index) {
                      final comment = items[index];
                      final id = '${comment['id'] ?? ''}';
                      final author = communityAuthorName(comment);
                      final photoUrl = communityAuthorPhotoUrl(comment);
                      return ListTile(
                        leading: CircleAvatar(
                          radius: 16,
                          backgroundImage: photoUrl == null ? null : NetworkImage(photoUrl),
                          child: photoUrl == null ? Text(author.substring(0, 1).toUpperCase()) : null,
                        ),
                        title: Text('${comment['content'] ?? ''}'),
                        subtitle: Text(author, style: const TextStyle(fontSize: 11)),
                        trailing: IconButton(
                          icon: const Icon(Icons.flag_outlined, size: 16),
                          onPressed: () => widget.onReport(id),
                        ),
                      );
                    },
                  );
                },
              ),
            ),
            Padding(
              padding: const EdgeInsets.all(12),
              child: Row(children: [
                Expanded(child: TextField(
                  controller: _controller,
                  decoration: const InputDecoration(hintText: 'Write a comment', border: OutlineInputBorder()),
                )),
                const SizedBox(width: 8),
                _sending
                    ? const SizedBox(width: 24, height: 24, child: CircularProgressIndicator(strokeWidth: 2))
                    : ElevatedButton(onPressed: _send, child: const Text('Send')),
              ]),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _send() async {
    final content = _controller.text.trim();
    if (content.isEmpty) return;
    setState(() => _sending = true);
    try {
      await ref.read(communityServiceProvider).addComment(widget.postId, content);
      _controller.clear();
      ref.invalidate(communityCommentsStreamProvider(widget.postId));
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Could not comment: $e')));
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }
}
