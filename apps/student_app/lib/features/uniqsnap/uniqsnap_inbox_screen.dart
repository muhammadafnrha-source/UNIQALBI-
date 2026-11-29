// Realtime UniqSnap inbox + one-time story viewer.
//
// Metadata arrives from Firestore snapshots; the short-lived signed media URL
// is requested only when the recipient opens a snap. The viewer calls
// `/view-end` exactly once (timer, close or back), then evicts the decoded
// image from the in-memory cache.
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:uniqalbi_design_system/design_system.dart';
import 'package:uniqalbi_shared_models/shared_models.dart';

import '../../services/realtime_providers.dart';
import '../../services/uniqsnap_service.dart';
import '../../utils/app_helpers.dart';

class UniqSnapInboxScreen extends ConsumerStatefulWidget {
  const UniqSnapInboxScreen({super.key});

  @override
  ConsumerState<UniqSnapInboxScreen> createState() => _UniqSnapInboxScreenState();
}

class _UniqSnapInboxScreenState extends ConsumerState<UniqSnapInboxScreen> {
  bool _opening = false;

  @override
  Widget build(BuildContext context) {
    final snaps = ref.watch(uniqsnapInboxStreamProvider);
    return Scaffold(
      appBar: GlassAppBar(
        title: 'UniqSnap Inbox',
        actions: [
          IconButton(
            tooltip: 'Refresh',
            onPressed: () => ref.invalidate(uniqsnapInboxStreamProvider),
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
        error: (error, _) => ErrorState(
          message: 'Could not load snaps: $error',
          onRetry: () => ref.invalidate(uniqsnapInboxStreamProvider),
        ),
        data: (items) {
          if (items.isEmpty) {
            return const EmptyState(
              title: 'No snaps yet',
              subtitle: 'Snaps sent to you will appear here and disappear after viewing',
              icon: Icons.photo_camera_back_outlined,
            );
          }
          return ListView.separated(
            padding: const EdgeInsets.all(16),
            itemCount: items.length,
            separatorBuilder: (_, __) => const SizedBox(height: 8),
            itemBuilder: (_, index) => _snapCard(items[index]),
          );
        },
      ),
    );
  }

  Widget _snapCard(UniqSnap snap) {
    final sender = snap.senderId.isEmpty ? 'a classmate' : '${snap.senderId.substring(0, snap.senderId.length.clamp(0, 8))}…';
    return GlassCard(
      child: ListTile(
        leading: const Icon(Icons.photo_camera_back, color: Color(0xFFFF6B00)),
        title: Text('${snap.mediaType} from $sender'),
        subtitle: Text('Received ${_formatTime(snap.createdAt)} • expires ${_formatTime(snap.expiresAt)}'),
        trailing: _opening
            ? const SizedBox(width: 24, height: 24, child: CircularProgressIndicator(strokeWidth: 2))
            : ElevatedButton(
                onPressed: () => _openSnap(snap),
                child: const Text('View once'),
              ),
      ),
    );
  }

  String _formatTime(DateTime value) {
    final local = value.toLocal();
    return '${local.hour.toString().padLeft(2, '0')}:${local.minute.toString().padLeft(2, '0')}';
  }

  Future<void> _openSnap(UniqSnap snap) async {
    if (snap.id.isEmpty || _opening) return;
    setState(() => _opening = true);
    final svc = ref.read(uniqsnapServiceProvider);
    try {
      final session = await svc.openSnap(snap.id);
      final viewUrl = session['viewUrl'] as String?;
      final sessionId = session['sessionId'] as String?;
      final duration = (session['viewingDurationSec'] as num?)?.toInt() ?? 10;
      final mediaType = '${session['mediaType'] ?? snap.mediaType}';
      if (viewUrl == null || !mounted) return;
      await showDialog<void>(
        context: context,
        barrierDismissible: false,
        builder: (_) => _SnapStoryViewer(
          viewUrl: viewUrl,
          mediaType: mediaType,
          duration: duration > 0 ? duration : 10,
          onEnd: () async {
            if (sessionId != null) await svc.viewEnd(snap.id, sessionId);
            svc.evictViewedMedia(viewUrl);
          },
          onReport: () => _showReportDialog(snap.id),
        ),
      );
      if (mounted) ref.invalidate(uniqsnapInboxStreamProvider);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Could not open snap: $e')));
      }
      ref.invalidate(uniqsnapInboxStreamProvider);
    } finally {
      if (mounted) setState(() => _opening = false);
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
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Report submitted')));
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Could not report snap: $e')));
    }
  }
}

/// Story-style viewer with a single, guarded exit path. The backend holds the
/// claim while the session is active, so closing/back/timer all converge on
/// one `view-end` call.
class _SnapStoryViewer extends StatefulWidget {
  const _SnapStoryViewer({
    required this.viewUrl,
    required this.mediaType,
    required this.duration,
    required this.onEnd,
    required this.onReport,
  });

  final String viewUrl;
  final String mediaType;
  final int duration;
  final Future<void> Function() onEnd;
  final VoidCallback onReport;

  @override
  State<_SnapStoryViewer> createState() => _SnapStoryViewerState();
}

class _SnapStoryViewerState extends State<_SnapStoryViewer>
    with TickerProviderStateMixin, WidgetsBindingObserver {
  late final AnimationController _progress;
  bool _ended = false;

  @override
  void initState() {
    super.initState();
    _progress = AnimationController(vsync: this, duration: Duration(seconds: widget.duration));
    _progress.addStatusListener((status) {
      if (status == AnimationStatus.completed) unawaited(_finish());
    });
    WidgetsBinding.instance.addObserver(this);
    unawaited(_progress.forward());
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused || state == AppLifecycleState.detached || state == AppLifecycleState.hidden) {
      unawaited(_finish());
    }
  }

  Future<void> _finish() async {
    if (_ended) return;
    _ended = true;
    _progress.stop();
    try {
      await widget.onEnd();
    } catch (e) {
      debugPrint('Could not end snap view: $e');
    }
    if (mounted && Navigator.of(context).canPop()) {
      Navigator.of(context).pop();
    }
  }

  void _report() {
    unawaited(() async {
      await _finish();
      widget.onReport();
    }());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _progress.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return PopScope<void>(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) unawaited(_finish());
      },
      child: Dialog(
        backgroundColor: Colors.black,
        insetPadding: const EdgeInsets.all(12),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            AnimatedBuilder(
              animation: _progress,
              builder: (_, __) => LinearProgressIndicator(
                value: _progress.value,
                backgroundColor: Colors.white24,
                color: AppColors.primaryOrange,
                minHeight: 3,
              ),
            ),
            if (widget.mediaType == 'photo')
              ConstrainedBox(
                constraints: BoxConstraints(
                  maxWidth: MediaQuery.of(context).size.width - 24,
                  maxHeight: MediaQuery.of(context).size.height * 0.68,
                ),
                child: Image.network(
                  widget.viewUrl,
                  fit: BoxFit.contain,
                  gaplessPlayback: true,
                  errorBuilder: (_, __, ___) => const Padding(
                    padding: EdgeInsets.all(48),
                    child: Text('Media unavailable', style: TextStyle(color: Colors.white)),
                  ),
                ),
              )
            else
              const Padding(
                padding: EdgeInsets.all(48),
                child: Text('Video snaps cannot be played here yet.', textAlign: TextAlign.center,
                    style: TextStyle(color: Colors.white)),
              ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              child: Row(
                children: [
                  TextButton(
                    onPressed: _report,
                    child: const Text('Report', style: TextStyle(color: Colors.redAccent)),
                  ),
                  const Spacer(),
                  TextButton(
                    onPressed: _finish,
                    child: const Text('Close', style: TextStyle(color: Colors.white)),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
