// University-scoped Instagram-style UniqSnap stories.
//
// Metadata arrives from the live Firestore story feed; the short-lived signed
// media URL is requested only when a story is opened. Viewed snaps leave the
// unseen set immediately and the viewer calls `/view-end` exactly once before
// evicting the decoded image from the in-memory cache.
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:uniqalbi_design_system/design_system.dart';
import 'package:uniqalbi_shared_models/shared_models.dart';

import '../../services/realtime_providers.dart';
import '../../services/uniqsnap_service.dart';
import '../../utils/app_helpers.dart';

/// One opened snap's short-lived viewing session.
class StorySession {
  const StorySession({
    required this.snapId,
    required this.sessionId,
    required this.viewUrl,
    required this.mediaType,
    required this.durationSec,
  });

  final String snapId;
  final String sessionId;
  final String viewUrl;
  final String mediaType;
  final int durationSec;
}

/// Sender tray item. [`hasUnseen`] drives the orange ring; fully viewed groups
/// stay visible with a muted ring but can never be replayed from the UI.
class StoryGroup {
  const StoryGroup({
    required this.senderId,
    required this.senderDisplayName,
    required this.senderPhotoUrl,
    required this.snaps,
  });

  final String senderId;
  final String senderDisplayName;
  final String? senderPhotoUrl;
  final List<UniqSnap> snaps;

  bool get isOwn => snaps.any((snap) => snap.isOwn);
  bool get hasUnseen => snaps.any((snap) => !snap.viewedByMe && !snap.isOwn);
  UniqSnap get latest => snaps.reduce((a, b) => a.createdAt.isAfter(b.createdAt) ? a : b);
}

/// Rules/index failures are transient read-path errors, not Worker failures.
bool _isFirestorePermissionFailure(Object error) {
  final message = error.toString().toLowerCase();
  return message.contains('permission-denied') ||
      message.contains('permission_denied') ||
      (message.contains('cloud_firestore') && message.contains('failed-precondition'));
}

/// Expired, deleted and already-hidden snaps never reach the tray/viewer.
List<UniqSnap> visibleStorySnaps(List<UniqSnap> snaps, Set<String> hiddenIds) {
  return snaps
      .where((snap) =>
          snap.status == 'active' &&
          !snap.isExpired &&
          !hiddenIds.contains(snap.id) &&
          snap.id.isNotEmpty)
      .toList(growable: false);
}

/// Groups active snaps by sender, unseen groups first, newest activity first.
List<StoryGroup> groupSnapsBySender(List<UniqSnap> snaps) {
  final buckets = <String, List<UniqSnap>>{};
  for (final snap in snaps) {
    buckets.putIfAbsent(snap.senderId, () => <UniqSnap>[]).add(snap);
  }
  final groups = buckets.entries.map((entry) {
    final ordered = entry.value.toList()
      ..sort((a, b) => a.createdAt.compareTo(b.createdAt));
    final withPhoto = ordered.lastWhere(
      (snap) => snap.senderPhotoUrl != null,
      orElse: () => ordered.first,
    );
    return StoryGroup(
      senderId: entry.key,
      senderDisplayName: ordered.first.displaySenderName,
      senderPhotoUrl: withPhoto.senderPhotoUrl,
      snaps: List<UniqSnap>.unmodifiable(ordered),
    );
  }).toList();
  groups.sort((a, b) {
    final bySeen = (a.hasUnseen ? 0 : 1).compareTo(b.hasUnseen ? 0 : 1);
    if (bySeen != 0) return bySeen;
    return b.latest.createdAt.compareTo(a.latest.createdAt);
  });
  return groups;
}

class UniqSnapInboxScreen extends ConsumerStatefulWidget {
  const UniqSnapInboxScreen({super.key});

  @override
  ConsumerState<UniqSnapInboxScreen> createState() => _UniqSnapInboxScreenState();
}

class _UniqSnapInboxScreenState extends ConsumerState<UniqSnapInboxScreen> {
  final Set<String> _hiddenIds = <String>{};
  Map<String, dynamic>? _windowStatus;
  bool _opening = false;

  @override
  void initState() {
    super.initState();
    unawaited(_loadWindowStatus());
  }

  Future<void> _loadWindowStatus() async {
    try {
      final status = await ref.read(uniqsnapServiceProvider).windowStatus();
      if (mounted) setState(() => _windowStatus = status);
    } catch (_) {
      if (mounted) setState(() => _windowStatus = null);
    }
  }

  int? get _remaining {
    final value = _windowStatus?['remaining'];
    if (value is num) return value.toInt();
    if (value is String) return int.tryParse(value);
    return null;
  }

  String get _windowLabel => '${_windowStatus?['label'] ?? 'Today’s snaps'}';

  String get _windowSummary {
    final remaining = _remaining;
    if (remaining == null) return _windowLabel;
    if (remaining <= 0) return '$_windowLabel complete — come back in the next window';
    return '$_windowLabel · $remaining snaps left';
  }

  @override
  Widget build(BuildContext context) {
    final snaps = ref.watch(uniqsnapInboxStreamProvider);
    final viewed = ref.watch(uniqsnapViewsStreamProvider).value ?? const <String>{};

    return Scaffold(
      appBar: GlassAppBar(
        title: 'UniqSnap Stories',
        actions: [
          IconButton(
            tooltip: 'Add a snap',
            onPressed: () => context.go('/uniqsnap/camera'),
            icon: const Icon(Icons.camera_alt),
          ),
          IconButton(
            tooltip: 'Refresh',
            onPressed: () {
              ref.invalidate(uniqsnapInboxStreamProvider);
              ref.invalidate(uniqsnapViewsStreamProvider);
              unawaited(_loadWindowStatus());
            },
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton(
        onPressed: () => context.go('/uniqsnap/camera'),
        child: const Icon(Icons.camera_alt),
      ),
      body: snaps.when(
        loading: () => const LoadingState(),
        error: (error, _) {
          // A Firestore rule/index rejection is not a story failure: the
          // provider falls back to the Worker feed. Keep the tray usable if a
          // late error event reaches the widget tree.
          if (_isFirestorePermissionFailure(error)) {
            return _storyBody(const <UniqSnap>[], viewed);
          }
          return ErrorState(
            message: 'Could not load stories: $error',
            onRetry: () => ref.invalidate(uniqsnapInboxStreamProvider),
          );
        },
        data: (items) => _storyBody(items, viewed),
      ),
    );
  }

  Widget _storyBody(List<UniqSnap> items, Set<String> viewed) {
    final flagged = visibleStorySnaps(items, _hiddenIds).map((snap) {
      return snap.copyWith(
        viewedByMe: snap.viewedByMe || viewed.contains(snap.id),
      );
    }).toList();
    final groups = groupSnapsBySender(flagged);
    return Column(
      children: [
        if (_windowStatus != null)
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
            color: (_remaining ?? 1) <= 0 ? Colors.orange.withValues(alpha: 0.15) : null,
            child: Text(
              _windowSummary,
              style: const TextStyle(fontSize: 12, color: Colors.white70),
            ),
          ),
        Expanded(
          child: groups.isEmpty
              ? const EmptyState(
                  title: 'No snaps yet',
                  subtitle: 'Stories from your university appear here and expire automatically',
                  icon: Icons.auto_stories_outlined,
                )
              : ListView.builder(
                  padding: const EdgeInsets.only(top: 16, bottom: 24),
                  itemCount: groups.length,
                  itemBuilder: (_, index) => _storyTile(groups[index]),
                ),
        ),
      ],
    );
  }

  Widget _storyTile(StoryGroup group) {
    final ringColor = group.hasUnseen ? AppColors.primaryOrange : Colors.grey;
    final label = group.isOwn ? 'Your story' : group.hasUnseen ? 'New story' : 'Viewed';
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      child: Semantics(
        button: true,
        label: '${group.senderDisplayName} ${group.hasUnseen ? 'unseen' : 'seen'} story',
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => group.hasUnseen ? _openGroup(group) : _showAlreadyViewed(group),
          child: Row(
            children: [
              Container(
                padding: const EdgeInsets.all(3),
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: Border.all(color: ringColor, width: 3),
                ),
                child: CircleAvatar(
                  radius: 30,
                  backgroundColor: Colors.grey.shade800,
                  backgroundImage:
                      group.senderPhotoUrl != null ? NetworkImage(group.senderPhotoUrl!) : null,
                  child: group.senderPhotoUrl == null
                      ? Text(
                          group.senderDisplayName.isEmpty
                              ? '?'
                              : group.senderDisplayName.substring(0, 1).toUpperCase(),
                          style: const TextStyle(color: Colors.white, fontSize: 20),
                        )
                      : null,
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      group.senderDisplayName,
                      style: const TextStyle(fontWeight: FontWeight.w600),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '$label · ${group.snaps.length} snap${group.snaps.length == 1 ? '' : 's'}',
                      style: TextStyle(
                        fontSize: 12,
                        color: group.hasUnseen ? Colors.white70 : Colors.grey,
                      ),
                    ),
                  ],
                ),
              ),
              Icon(Icons.chevron_right, color: group.hasUnseen ? AppColors.primaryOrange : Colors.grey),
            ],
          ),
        ),
      ),
    );
  }

  void _showAlreadyViewed(StoryGroup group) {
    _show(group.isOwn
        ? 'Your snap is already live in the university feed.'
        : 'You’ve already viewed this story.');
  }

  Future<void> _openGroup(StoryGroup group) async {
    if (_opening) return;
    final unopened = group.snaps.where((snap) => !snap.viewedByMe && !snap.isOwn).toList();
    if (unopened.isEmpty) {
      _showAlreadyViewed(group);
      return;
    }
    setState(() => _opening = true);
    try {
      await Navigator.of(context).push<bool>(
        MaterialPageRoute<bool>(
          builder: (_) => _StoryViewer(
            snaps: unopened,
            initialIndex: 0,
            openSnap: _openSnapForStory,
            endSession: _endSession,
            markViewed: _markViewed,
            onReport: _showReportDialog,
          ),
        ),
      );
    } finally {
      if (mounted) setState(() => _opening = false);
    }
  }

  Future<StorySession?> _openSnapForStory(UniqSnap snap) async {
    final svc = ref.read(uniqsnapServiceProvider);
    try {
      final data = await svc.openSnap(snap.id);
      final viewUrl = '${data['viewUrl'] ?? ''}';
      if (viewUrl.isEmpty) throw StateError('Media URL is unavailable');
      return StorySession(
        snapId: snap.id,
        sessionId: '${data['sessionId'] ?? ''}',
        viewUrl: viewUrl,
        mediaType: '${data['mediaType'] ?? snap.mediaType}',
        durationSec: (data['viewingDurationSec'] as num?)?.toInt() ?? 10,
      );
    } on UniqSnapAlreadyViewedException catch (_) {
      // Worker already has a view document: hide it locally and keep going.
      _markViewed(snap.id);
      _show('You already viewed this snap.');
      return null;
    } catch (error) {
      _show('Could not open snap: $error');
      return null;
    }
  }

  Future<void> _endSession(StorySession session) async {
    final svc = ref.read(uniqsnapServiceProvider);
    try {
      if (session.sessionId.isNotEmpty) {
        await svc.viewEnd(session.snapId, session.sessionId);
      }
    } finally {
      svc.evictViewedMedia(session.viewUrl);
    }
  }

  void _markViewed(String snapId) {
    if (_hiddenIds.add(snapId)) {
      ref.invalidate(uniqsnapInboxStreamProvider);
      ref.invalidate(uniqsnapViewsStreamProvider);
    }
  }

  Future<void> _showReportDialog(String snapId) async {
    final reason = await showDialog<String>(
      context: context,
      builder: (dialogContext) => SimpleDialog(
        title: const Text('Report snap'),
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
      await ref.read(uniqsnapServiceProvider).reportSnap(snapId, reason);
      if (mounted) _show('Report submitted');
    } catch (error) {
      if (mounted) _show('Could not report snap: $error');
    }
  }

  void _show(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
  }
}

/// Full-screen paged story viewer. One guarded exit path (`_close`) makes
/// timer, swipe, back, close and lifecycle changes converge on one `view-end`.
class _StoryViewer extends StatefulWidget {
  const _StoryViewer({
    required this.snaps,
    required this.initialIndex,
    required this.openSnap,
    required this.endSession,
    required this.markViewed,
    required this.onReport,
  });

  final List<UniqSnap> snaps;
  final int initialIndex;
  final Future<StorySession?> Function(UniqSnap snap) openSnap;
  final Future<void> Function(StorySession session) endSession;
  final void Function(String snapId) markViewed;
  final void Function(String snapId) onReport;

  @override
  State<_StoryViewer> createState() => _StoryViewerState();
}

class _StoryViewerState extends State<_StoryViewer>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  late final PageController _pageController;
  late final AnimationController _progress;
  int _current = 0;
  int _loadToken = 0;
  StorySession? _session;
  bool _loading = true;
  bool _closing = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _current = widget.initialIndex.clamp(0, widget.snaps.length - 1);
    _pageController = PageController(initialPage: _current);
    _progress = AnimationController(vsync: this);
    _progress.addStatusListener((status) {
      if (status == AnimationStatus.completed) unawaited(_advance());
    });
    WidgetsBinding.instance.addObserver(this);
    unawaited(_load());
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden ||
        state == AppLifecycleState.detached) {
      unawaited(_close());
    }
  }

  Future<void> _load() async {
    final token = ++_loadToken;
    _progress.stop();
    if (mounted) {
      setState(() {
        _session = null;
        _loading = true;
        _error = null;
      });
    }
    final snap = widget.snaps[_current];
    try {
      final session = await widget.openSnap(snap);
      if (!mounted || token != _loadToken) return;
      if (session == null) {
        // `openSnap` already handled the reason (including a 409 "Already
        // viewed", which hides the snap locally). Advance without surfacing a
        // stale error over the next story.
        setState(() => _loading = false);
        await _advance();
        return;
      }
      widget.markViewed(snap.id);
      if (!mounted) return;
      setState(() {
        _session = session;
        _loading = false;
      });
      _progress.duration = Duration(seconds: session.durationSec > 0 ? session.durationSec : 10);
      await _progress.forward(from: 0);
    } catch (error) {
      if (!mounted || token != _loadToken) return;
      setState(() {
        _loading = false;
        _error = '$error';
      });
    }
  }

  Future<void> _finishSession() async {
    _progress.stop();
    final session = _session;
    _session = null;
    if (session == null) return;
    try {
      await widget.endSession(session);
    } catch (error) {
      debugPrint('Could not end snap view: $error');
    }
  }

  Future<void> _advance() async {
    if (_closing) return;
    await _finishSession();
    if (!mounted) return;
    if (_current < widget.snaps.length - 1) {
      await _pageController.animateToPage(
        _current + 1,
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOut,
      );
    } else {
      await _close();
    }
  }

  Future<void> _close() async {
    if (_closing) return;
    _closing = true;
    await _finishSession();
    if (mounted && Navigator.of(context).canPop()) {
      Navigator.of(context).pop();
    }
  }

  void _report() {
    final snapId = widget.snaps[_current].id;
    unawaited(() async {
      await _finishSession();
      if (mounted && Navigator.of(context).canPop()) {
        Navigator.of(context).pop();
      }
      widget.onReport(snapId);
    }());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _progress.dispose();
    _pageController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final snap = widget.snaps[_current];
    return PopScope<void>(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) unawaited(_close());
      },
      child: Scaffold(
        backgroundColor: Colors.black,
        body: SafeArea(
          child: Stack(
            children: [
              GestureDetector(
                onVerticalDragUpdate: (details) {
                  if ((details.primaryDelta ?? 0) > 12) unawaited(_close());
                },
                child: PageView.builder(
                  controller: _pageController,
                  itemCount: widget.snaps.length,
                  onPageChanged: (index) {
                    if (index == _current) return;
                    _current = index;
                    unawaited(_load());
                  },
                  itemBuilder: (_, index) => _StoryPage(
                    snap: widget.snaps[index],
                    session: index == _current ? _session : null,
                    loading: index == _current && _loading,
                    error: index == _current ? _error : null,
                    onTapRight: _advance,
                    onTapLeft: () async {
                      if (_current > 0) {
                        await _pageController.animateToPage(
                          _current - 1,
                          duration: const Duration(milliseconds: 220),
                          curve: Curves.easeOut,
                        );
                      }
                    },
                  ),
                ),
              ),
              Positioned(
                top: 8,
                left: 12,
                right: 12,
                child: AnimatedBuilder(
                  animation: _progress,
                  builder: (_, __) => Row(
                    children: List<Widget>.generate(widget.snaps.length, (index) {
                      final value = index < _current
                          ? 1.0
                          : index == _current
                              ? _progress.value
                              : 0.0;
                      return Expanded(
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 1.5),
                          child: LinearProgressIndicator(
                            value: value,
                            minHeight: 3,
                            backgroundColor: Colors.white24,
                            color: AppColors.primaryOrange,
                          ),
                        ),
                      );
                    }),
                  ),
                ),
              ),
              Positioned(
                top: 20,
                left: 12,
                right: 12,
                child: Row(
                  children: [
                    CircleAvatar(
                      radius: 18,
                      backgroundColor: Colors.grey.shade800,
                      child: Text(
                        snap.displaySenderName.isEmpty ? '?' : snap.displaySenderName[0].toUpperCase(),
                        style: const TextStyle(color: Colors.white),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        snap.displaySenderName,
                        style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w600),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    IconButton(
                      tooltip: 'Report',
                      onPressed: _report,
                      icon: const Icon(Icons.flag_outlined, color: Colors.white),
                    ),
                    IconButton(
                      tooltip: 'Close',
                      onPressed: _close,
                      icon: const Icon(Icons.close, color: Colors.white),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _StoryPage extends StatelessWidget {
  const _StoryPage({
    required this.snap,
    required this.session,
    required this.loading,
    required this.error,
    required this.onTapRight,
    required this.onTapLeft,
  });

  final UniqSnap snap;
  final StorySession? session;
  final bool loading;
  final String? error;
  final Future<void> Function() onTapRight;
  final Future<void> Function() onTapLeft;

  @override
  Widget build(BuildContext context) {
    final body = _buildBody(context);
    return LayoutBuilder(
      builder: (context, constraints) => GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapUp: (details) {
          if (details.localPosition.dx < constraints.maxWidth / 2) {
            unawaited(onTapLeft());
          } else {
            unawaited(onTapRight());
          }
        },
        child: SizedBox.expand(child: body),
      ),
    );
  }

  Widget _buildBody(BuildContext context) {
    if (loading) return const Center(child: CircularProgressIndicator(color: Colors.white));
    if (error != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Text(error!, textAlign: TextAlign.center,
              style: const TextStyle(color: Colors.white70)),
        ),
      );
    }
    final current = session;
    if (current == null) {
      return const Center(child: Icon(Icons.broken_image, color: Colors.white54, size: 48));
    }
    if (current.mediaType != 'photo') {
      // Video URLs are signed too; a graceful placeholder keeps photo stories
      // fully usable on devices without a player.
      return const Center(
        child: Padding(
          padding: EdgeInsets.all(32),
          child: Text(
            'Video story preview is unavailable on this device.',
            textAlign: TextAlign.center,
            style: TextStyle(color: Colors.white70),
          ),
        ),
      );
    }
    return Image.network(
      current.viewUrl,
      fit: BoxFit.contain,
      gaplessPlayback: true,
      errorBuilder: (_, __, ___) => const Center(
        child: Padding(
          padding: EdgeInsets.all(32),
          child: Text('Media unavailable', style: TextStyle(color: Colors.white70)),
        ),
      ),
    );
  }
}
