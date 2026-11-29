// UniqSnap capture → compress → upload → one-time view client.
import 'dart:async';
import 'dart:typed_data';
import 'package:camera/camera.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import 'package:uniqalbi_design_system/design_system.dart';
import '../../services/uniqsnap_service.dart';
import '../../utils/media_compressor.dart';

class UniqSnapCameraScreen extends ConsumerStatefulWidget {
  const UniqSnapCameraScreen({super.key});

  @override
  ConsumerState<UniqSnapCameraScreen> createState() => _UniqSnapCameraScreenState();
}

class _UniqSnapCameraScreenState extends ConsumerState<UniqSnapCameraScreen> {
  CameraController? _controller;
  List<CameraDescription> _cameras = [];
  bool _initialized = false;
  bool _capturing = false;
  bool _sending = false;
  Uint8List? _imageBytes;
  int _originalBytes = 0;
  String? _recipientId;
  final _searchCtrl = TextEditingController();
  List<UniqSnapUser> _searchResults = [];
  List<UniqSnapUser> _recent = [];
  Timer? _searchDebounce;

  @override
  void initState() {
    super.initState();
    _initCamera();
    _loadRecents();
  }

  Future<void> _initCamera() async {
    try {
      _cameras = await availableCameras();
      if (_cameras.isEmpty) return;
      _controller = CameraController(_cameras.first, ResolutionPreset.medium, enableAudio: false);
      await _controller!.initialize();
      if (mounted) setState(() => _initialized = true);
    } catch (e) {
      debugPrint('Camera unavailable: $e');
    }
  }

  Future<void> _loadRecents() async {
    try {
      final users = await ref.read(uniqsnapServiceProvider).recentRecipients();
      if (mounted) setState(() => _recent = users);
    } catch (_) {
      // Recents are optional; manual entry still works.
    }
  }

  Future<void> _capture() async {
    if (_controller == null || !_controller!.value.isInitialized || _capturing) return;
    setState(() => _capturing = true);
    try {
      final file = await _controller!.takePicture();
      final bytes = await file.readAsBytes();
      if (mounted) {
        setState(() {
          _originalBytes = bytes.length;
          _imageBytes = bytes;
        });
      }
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Capture failed: $e')));
    } finally {
      if (mounted) setState(() => _capturing = false);
    }
  }

  Future<void> _pickFromGallery() async {
    try {
      final file = await ImagePicker().pickImage(source: ImageSource.gallery, imageQuality: 90);
      if (file == null) return;
      final bytes = await file.readAsBytes();
      if (mounted) {
        setState(() {
          _originalBytes = bytes.length;
          _imageBytes = bytes;
        });
      }
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Could not pick image: $e')));
    }
  }

  void _onSearchChanged(String value) {
    _searchDebounce?.cancel();
    _searchDebounce = Timer(const Duration(milliseconds: 350), () async {
      try {
        final results = await ref.read(uniqsnapServiceProvider).searchUsers(value);
        if (mounted) setState(() => _searchResults = results);
      } catch (_) {
        if (mounted) setState(() => _searchResults = []);
      }
    });
  }

  Future<void> _send() async {
    final bytes = _imageBytes;
    final recipient = _recipientId;
    if (bytes == null || recipient == null || recipient.isEmpty || _sending) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Choose a recipient first')));
      return;
    }
    setState(() => _sending = true);
    try {
      final compressed = await mediaCompressor.compressImage(bytes);
      final svc = ref.read(uniqsnapServiceProvider);
      final auth = await svc.requestUploadAuth(
        mediaType: 'photo',
        sizeBytes: compressed.length,
        recipientId: recipient,
        mimeType: 'image/jpeg',
      );
      await svc.uploadBytes('${auth['uploadUrl']}', compressed, 'image/jpeg');
      await svc.createSnap(
        snapId: '${auth['snapId']}',
        key: '${auth['key']}',
        recipientId: recipient,
        mediaType: 'photo',
        sizeBytes: compressed.length,
      );
      if (mounted) {
        setState(() {
          _imageBytes = null;
          _recipientId = null;
          _searchCtrl.clear();
          _searchResults = [];
        });
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Snap sent (${(compressed.length / 1024).toStringAsFixed(0)} KB)')),
        );
      }
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Send failed: $e')));
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  @override
  void dispose() {
    _searchDebounce?.cancel();
    _searchCtrl.dispose();
    _controller?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        title: const Text('UniqSnap', style: TextStyle(color: Colors.white)),
        actions: [
          IconButton(
            tooltip: 'Inbox',
            onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const UniqSnapInboxScreen())),
            icon: const Icon(Icons.inbox, color: Colors.white),
          ),
        ],
      ),
      body: _imageBytes != null
          ? _buildPreview()
          : _initialized && _controller != null
              ? Stack(children: [
                  CameraPreview(_controller!),
                  Positioned(
                    bottom: 40,
                    left: 0,
                    right: 0,
                    child: Center(
                      child: GestureDetector(
                        onTap: _capture,
                        child: Container(
                          width: 72,
                          height: 72,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            border: Border.all(color: Colors.white, width: 4),
                            color: _capturing ? Colors.white54 : Colors.transparent,
                          ),
                        ),
                      ),
                    ),
                  ),
                  Positioned(
                    bottom: 16,
                    right: 16,
                    child: IconButton(
                      tooltip: 'Pick from gallery',
                      onPressed: _pickFromGallery,
                      icon: const Icon(Icons.photo_library, color: Colors.white),
                    ),
                  ),
                ])
              : Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Text('Camera not available on this device', style: TextStyle(color: Colors.white)),
                      const SizedBox(height: 16),
                      ElevatedButton.icon(
                        onPressed: _pickFromGallery,
                        icon: const Icon(Icons.photo_library),
                        label: const Text('Pick from gallery'),
                      ),
                    ],
                  ),
                ),
    );
  }

  Widget _buildPreview() {
    return SafeArea(
      child: Column(
        children: [
          Expanded(child: Image.memory(_imageBytes!, fit: BoxFit.contain)),
          Container(
            padding: const EdgeInsets.all(16),
            color: const Color(0xFF1C1C1E),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'Original ${(_originalBytes / 1024).toStringAsFixed(0)} KB — compressed before upload',
                  style: const TextStyle(color: Colors.grey, fontSize: 12),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: _searchCtrl,
                  style: const TextStyle(color: Colors.white),
                  onChanged: _onSearchChanged,
                  decoration: const InputDecoration(
                    labelText: 'Search recipient by name',
                    labelStyle: TextStyle(color: Colors.grey),
                    prefixIcon: Icon(Icons.search, color: Colors.grey),
                    border: OutlineInputBorder(),
                  ),
                ),
                if (_searchResults.isNotEmpty)
                  SizedBox(
                    height: 90,
                    child: ListView.builder(
                      itemCount: _searchResults.length,
                      itemBuilder: (_, i) {
                        final u = _searchResults[i];
                        return ListTile(
                          dense: true,
                          title: Text(u.displayName, style: const TextStyle(color: Colors.white)),
                          subtitle: Text(u.email, style: const TextStyle(color: Colors.grey, fontSize: 11)),
                          selected: _recipientId == u.id,
                          onTap: () => setState(() {
                            _recipientId = u.id;
                            _searchCtrl.text = u.displayName;
                            _searchResults = [];
                          }),
                        );
                      },
                    ),
                  ),
                if (_recent.isNotEmpty)
                  SizedBox(
                    height: 44,
                    child: ListView.separated(
                      scrollDirection: Axis.horizontal,
                      itemCount: _recent.length,
                      separatorBuilder: (_, __) => const SizedBox(width: 8),
                      itemBuilder: (_, i) {
                        final u = _recent[i];
                        return ActionChip(
                          label: Text(u.displayName),
                          onPressed: () => setState(() {
                            _recipientId = u.id;
                            _searchCtrl.text = u.displayName;
                          }),
                        );
                      },
                    ),
                  ),
                const SizedBox(height: 8),
                if (_recipientId != null)
                  Text('Recipient: $_recipientId', style: const TextStyle(color: Color(0xFFFF6B00), fontSize: 12)),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: _sending ? null : () => setState(() => _imageBytes = null),
                        icon: const Icon(Icons.refresh),
                        label: const Text('Retake'),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: ElevatedButton.icon(
                        onPressed: _sending ? null : _send,
                        icon: _sending
                            ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                            : const Icon(Icons.send),
                        label: const Text('Send snap'),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class UniqSnapInboxScreen extends ConsumerStatefulWidget {
  const UniqSnapInboxScreen({super.key});

  @override
  ConsumerState<UniqSnapInboxScreen> createState() => _UniqSnapInboxScreenState();
}

class _UniqSnapInboxScreenState extends ConsumerState<UniqSnapInboxScreen> {
  final bool _refreshing = false;

  @override
  Widget build(BuildContext context) {
    final svc = ref.watch(uniqsnapServiceProvider);
    return Scaffold(
      appBar: GlassAppBar(
        title: 'UniqSnap Inbox',
        actions: [
          IconButton(
            onPressed: () => setState(() {}),
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton(
        onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const UniqSnapCameraScreen())),
        child: const Icon(Icons.camera_alt),
      ),
      body: FutureBuilder<List<Map<String, dynamic>>>(
        future: svc.getInbox(),
        builder: (ctx, snap) {
          if (snap.connectionState == ConnectionState.waiting && !_refreshing) return const LoadingState();
          if (snap.hasError) return ErrorState(message: '${snap.error}');
          final items = snap.data ?? [];
          if (items.isEmpty) {
            return const EmptyState(
              title: 'No snaps yet',
              subtitle: 'Snaps sent to you will appear here and disappear after viewing',
              icon: Icons.photo_camera_back_outlined,
            );
          }
          return ListView.builder(
            padding: const EdgeInsets.all(16),
            itemCount: items.length,
            itemBuilder: (_, i) {
              final s = items[i];
              final sender = '${s['senderId'] ?? ''}';
              return GlassCard(
                child: ListTile(
                  leading: const Icon(Icons.photo, color: Color(0xFFFF6B00)),
                  title: Text('${s['mediaType'] ?? 'photo'} from ${sender.length > 8 ? sender.substring(0, 8) : sender}'),
                  subtitle: Text('Status: ${s['status'] ?? ''}'),
                  trailing: ElevatedButton(
                    onPressed: () => _openSnap(context, svc, '${s['id'] ?? ''}'),
                    child: const Text('View once'),
                  ),
                ),
              );
            },
          );
        },
      ),
    );
  }

  Future<void> _openSnap(BuildContext context, UniqSnapService svc, String id) async {
    if (id.isEmpty) return;
    try {
      final session = await svc.openSnap(id);
      final viewUrl = session['viewUrl'] as String?;
      final sessionId = session['sessionId'] as String?;
      final duration = (session['viewingDurationSec'] as num?)?.toInt() ?? 10;
      if (viewUrl == null || !context.mounted) return;
      await showDialog(
        context: context,
        barrierDismissible: false,
        builder: (_) => _SnapViewerDialog(
          viewUrl: viewUrl,
          duration: duration,
          onEnd: () async {
            if (sessionId != null) await svc.viewEnd(id, sessionId);
          },
          onReport: (reason) => svc.reportSnap(id, reason),
        ),
      );
      if (mounted) setState(() {});
    } catch (e) {
      if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Could not open snap: $e')));
    }
  }
}

class _SnapViewerDialog extends StatefulWidget {
  final String viewUrl;
  final int duration;
  final Future<void> Function() onEnd;
  final Future<void> Function(String reason) onReport;
  const _SnapViewerDialog({
    required this.viewUrl,
    required this.duration,
    required this.onEnd,
    required this.onReport,
  });

  @override
  State<_SnapViewerDialog> createState() => _SnapViewerDialogState();
}

class _SnapViewerDialogState extends State<_SnapViewerDialog> {
  late int _remaining;
  Timer? _timer;
  bool _ended = false;

  @override
  void initState() {
    super.initState();
    _remaining = widget.duration;
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) return;
      setState(() => _remaining--);
      if (_remaining <= 0) _finish();
    });
  }

  Future<void> _finish() async {
    if (_ended) return;
    _ended = true;
    _timer?.cancel();
    await widget.onEnd();
    if (mounted) Navigator.of(context).pop();
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Dialog(
      backgroundColor: Colors.black,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Image.network(widget.viewUrl, fit: BoxFit.contain, gaplessPlayback: true),
          Padding(
            padding: const EdgeInsets.all(12),
            child: Row(
              children: [
                Text('Disappears in ${_remaining > 0 ? _remaining : 0}s', style: const TextStyle(color: Colors.grey)),
                const Spacer(),
                TextButton(
                  onPressed: () async {
                    await _finish();
                    if (mounted && context.mounted) {
                      showDialog(
                        context: context,
                        builder: (_) => AlertDialog(
                          title: const Text('Report snap'),
                          content: const Text('Why are you reporting this snap?'),
                          actions: [
                            for (final reason in ['inappropriate', 'harassment', 'spam'])
                              TextButton(
                                onPressed: () async {
                                  await widget.onReport(reason);
                                  if (context.mounted) Navigator.of(context).pop();
                                },
                                child: Text(reason),
                              ),
                          ],
                        ),
                      );
                    }
                  },
                  child: const Text('Report', style: TextStyle(color: Colors.redAccent)),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
