// UniqSnap capture → compress → university-story upload. The camera defaults
// to the front lens, never blocks the UI on a hung plugin, and always offers a
// gallery fallback. Inbox/viewing live in uniqsnap_inbox_screen.dart.
import 'dart:async';
import 'dart:typed_data';

import 'package:camera/camera.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';
import 'package:uniqalbi_design_system/design_system.dart';

import '../../services/realtime_providers.dart';
import '../../services/uniqsnap_service.dart';
import '../../utils/app_helpers.dart';
import '../../utils/media_compressor.dart';

/// Front camera first, with a deterministic fallback for devices that only
/// expose a back lens. Pure so it can be unit-tested without a camera plugin.
CameraDescription pickDefaultCamera(List<CameraDescription> cameras) {
  if (cameras.isEmpty) throw StateError('No cameras available');
  for (final camera in cameras) {
    if (camera.lensDirection == CameraLensDirection.front) return camera;
  }
  return cameras.first;
}

/// Friendly, actionable copy for permission/web/hardware/timeout failures.
String cameraErrorMessage(Object error) {
  final text = '$error'.toLowerCase();
  if (text.contains('timeout')) {
    return 'The camera took too long to start. Try again or pick from gallery.';
  }
  if (kIsWeb || text.contains('not supported') || text.contains('unsupported')) {
    return 'Camera capture is not available on this device. Pick a photo from your gallery.';
  }
  if (text.contains('permission') || text.contains('denied')) {
    return 'Camera permission was denied. Allow it in Settings or pick from gallery.';
  }
  if (text.contains('no camera') || text.contains('not found') || text.contains('empty')) {
    return 'No camera found on this device. Pick a photo from your gallery.';
  }
  if (error is CameraException) {
    return 'Camera unavailable (${error.code}). Pick a photo from your gallery.';
  }
  return 'Camera unavailable: $error';
}

class UniqSnapCameraScreen extends ConsumerStatefulWidget {
  const UniqSnapCameraScreen({super.key});

  @override
  ConsumerState<UniqSnapCameraScreen> createState() => _UniqSnapCameraScreenState();
}

class _UniqSnapCameraScreenState extends ConsumerState<UniqSnapCameraScreen>
    with WidgetsBindingObserver {
  CameraController? _controller;
  List<CameraDescription> _cameras = [];
  int _cameraIndex = 0;
  bool _hasSelectedCamera = false;
  bool _cameraLoading = true;
  bool _initialized = false;
  int _initToken = 0;
  bool _capturing = false;
  bool _sending = false;
  String? _cameraError;
  Map<String, dynamic>? _windowStatus;

  Uint8List? _imageBytes;
  int _originalBytes = 0;
  String _fallbackMimeType = 'image/jpeg';
  double? _uploadProgress;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    unawaited(_initCamera());
    unawaited(_loadWindowStatus());
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final controller = _controller;
    if (controller == null || !controller.value.isInitialized) return;
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden ||
        state == AppLifecycleState.detached) {
      unawaited(controller.pausePreview().catchError((Object _) {}));
    } else if (state == AppLifecycleState.resumed) {
      unawaited(controller.resumePreview().catchError((Object _) {}));
    }
  }

  Future<void> _initCamera() async {
    final token = ++_initToken;
    if (mounted) {
      setState(() {
        _cameraLoading = true;
        _initialized = false;
        _cameraError = null;
      });
    }

    List<CameraDescription> cameras;
    try {
      cameras = await availableCameras().timeout(const Duration(seconds: 5));
    } catch (error) {
      if (mounted && token == _initToken) {
        setState(() {
          _cameraLoading = false;
          _cameraError = cameraErrorMessage(error);
        });
      }
      return;
    }

    if (cameras.isEmpty) {
      if (mounted && token == _initToken) {
        setState(() {
          _cameras = const <CameraDescription>[];
          _cameraLoading = false;
          _cameraError = cameraErrorMessage(StateError('No camera found'));
        });
      }
      return;
    }

    if (!_hasSelectedCamera) {
      _cameraIndex = cameras.indexOf(pickDefaultCamera(cameras));
      _hasSelectedCamera = true;
    } else {
      _cameraIndex = _cameraIndex.clamp(0, cameras.length - 1);
    }

    final controller = CameraController(
      cameras[_cameraIndex],
      ResolutionPreset.medium,
      enableAudio: false,
    );
    try {
      await controller.initialize().timeout(const Duration(seconds: 8));
    } catch (error) {
      await controller.dispose().catchError((Object _) {});
      if (mounted && token == _initToken) {
        setState(() {
          _cameraLoading = false;
          _cameraError = cameraErrorMessage(error);
        });
      }
      return;
    }

    if (!mounted || token != _initToken) {
      await controller.dispose().catchError((Object _) {});
      return;
    }

    final previous = _controller;
    setState(() {
      _cameras = cameras;
      _controller = controller;
      _initialized = true;
      _cameraLoading = false;
      _cameraError = null;
    });
    if (previous != null && previous != controller) {
      await previous.dispose().catchError((Object _) {});
    }
  }

  Future<void> _switchCamera() async {
    if (_cameras.length < 2 || _cameraLoading) return;
    _cameraIndex = (_cameraIndex + 1) % _cameras.length;
    await _initCamera();
  }

  Future<void> _loadWindowStatus() async {
    try {
      final status = await ref.read(uniqsnapServiceProvider).windowStatus();
      if (mounted) setState(() => _windowStatus = status);
    } catch (_) {
      // Quota is advisory here; the Worker enforces the real limit on upload.
      if (mounted) setState(() => _windowStatus = null);
    }
  }

  int? get _remaining {
    final value = _windowStatus?['remaining'];
    if (value is num) return value.toInt();
    if (value is String) return int.tryParse(value);
    return null;
  }

  int get _quotaLimit {
    final value = _windowStatus?['limit'];
    if (value is num) return value.toInt();
    if (value is String) return int.tryParse(value) ?? 3;
    return 3;
  }

  String get _windowLabel => '${_windowStatus?['label'] ?? 'Today’s snaps'}';

  bool get _quotaExhausted {
    final remaining = _remaining;
    return remaining != null && remaining <= 0;
  }

  Future<void> _capture() async {
    final controller = _controller;
    if (controller == null || !controller.value.isInitialized || _capturing) return;
    setState(() => _capturing = true);
    try {
      final file = await controller.takePicture();
      final bytes = await file.readAsBytes();
      if (mounted) {
        setState(() {
          _originalBytes = bytes.length;
          _imageBytes = bytes;
          _fallbackMimeType = 'image/jpeg';
        });
      }
    } catch (error) {
      if (mounted) _show('Capture failed: $error');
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
          _fallbackMimeType = file.mimeType ?? imageMimeForBytes(bytes);
        });
      }
    } catch (error) {
      if (mounted) _show('Could not pick image: $error');
    }
  }

  Future<void> _send() async {
    final bytes = _imageBytes;
    if (bytes == null || _sending || _quotaExhausted) {
      _show(_quotaExhausted
          ? 'You’ve used all $_quotaLimit snaps for this window. Come back tomorrow.'
          : 'Pick or capture a photo first.');
      return;
    }
    setState(() {
      _sending = true;
      _uploadProgress = 0;
    });
    try {
      final compressed = await mediaCompressor.compressImage(bytes);
      // Compression may keep original PNG/WebP bytes; sign the real MIME type so
      // the presigned PUT header matches upload-auth.
      final mimeType = imageMimeForBytes(compressed, fallback: _fallbackMimeType);
      final svc = ref.read(uniqsnapServiceProvider);
      final auth = await svc.requestUploadAuth(
        mediaType: 'photo',
        sizeBytes: compressed.length,
        mimeType: mimeType,
      );
      await svc.uploadBytes(
        '${auth['uploadUrl'] ?? ''}',
        compressed,
        mimeType,
        onSendProgress: (sent, total) {
          if (mounted && total > 0) setState(() => _uploadProgress = sent / total);
        },
      );
      await svc.createSnap(
        snapId: '${auth['snapId'] ?? ''}',
        key: '${auth['key'] ?? ''}',
        mediaType: 'photo',
        sizeBytes: compressed.length,
      );

      // A new snap changes both the university story feed and the viewer's own
      // view state; refresh both so the tray is correct on the next visit.
      ref.invalidate(uniqsnapInboxStreamProvider);
      ref.invalidate(uniqsnapViewsStreamProvider);

      final remaining = _remaining;
      if (remaining != null && mounted) {
        setState(() {
          _windowStatus = <String, dynamic>{
            ..._windowStatus!,
            'remaining': (remaining - 1).clamp(0, _quotaLimit),
          };
        });
      }
      if (mounted) {
        setState(() => _imageBytes = null);
        _show('Snap shared with your university story feed (${(compressed.length / 1024).toStringAsFixed(0)} KB).');
      }
    } catch (error) {
      if (mounted) _show('Send failed: $error');
    } finally {
      if (mounted) {
        setState(() {
          _sending = false;
          _uploadProgress = null;
        });
      }
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _initToken++;
    _controller?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final activeCount = ref.watch(uniqsnapInboxStreamProvider).value?.length ?? 0;
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        title: const Text('UniqSnap', style: TextStyle(color: Colors.white)),
        actions: [
          Stack(
            alignment: Alignment.center,
            children: [
              IconButton(
                tooltip: 'Stories',
                onPressed: () => context.go('/uniqsnap/inbox'),
                icon: const Icon(Icons.auto_stories, color: Colors.white),
              ),
              if (activeCount > 0)
                Positioned(
                  right: 6,
                  top: 6,
                  child: CircleAvatar(
                    radius: 8,
                    backgroundColor: AppColors.primaryOrange,
                    child: Text('$activeCount', style: const TextStyle(color: Colors.white, fontSize: 9)),
                  ),
                ),
            ],
          ),
        ],
      ),
      body: SafeArea(
        child: Column(
          children: [
            if (_windowStatus != null) _buildQuotaBanner(),
            Expanded(child: _imageBytes != null ? _buildPreview(context) : _buildCamera(context)),
          ],
        ),
      ),
    );
  }

  Widget _buildQuotaBanner() {
    final remaining = _remaining;
    final message = _quotaExhausted
        ? '$_windowLabel complete — no snaps left in this window. Come back tomorrow.'
        : remaining == null
            ? _windowLabel
            : '$_windowLabel · $remaining of $_quotaLimit snaps left';
    return Container(
      width: double.infinity,
      color: _quotaExhausted ? const Color(0xFF4A2A12) : const Color(0xFF1C1C1E),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      child: Text(
        message,
        style: TextStyle(color: _quotaExhausted ? Colors.orangeAccent : Colors.white70, fontSize: 12),
      ),
    );
  }

  Widget _buildCamera(BuildContext context) {
    final controller = _controller;
    if (_initialized && controller != null) {
      return LayoutBuilder(
        builder: (context, constraints) {
          final previewWidth = constraints.maxWidth >= 900 ? 560.0 : constraints.maxWidth;
          return Center(
            child: Column(
              mainAxisSize: MainAxisSize.max,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(20),
                  child: SizedBox(
                    width: previewWidth,
                    child: AspectRatio(
                      aspectRatio: controller.value.aspectRatio,
                      child: CameraPreview(controller),
                    ),
                  ),
                ),
                const SizedBox(height: 28),
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    IconButton(
                      tooltip: 'Pick from gallery',
                      onPressed: _pickFromGallery,
                      icon: const Icon(Icons.photo_library, color: Colors.white),
                    ),
                    const SizedBox(width: 24),
                    GestureDetector(
                      onTap: _capture,
                      child: Container(
                        width: 72,
                        height: 72,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          border: Border.all(color: Colors.white, width: 4),
                          color: _capturing ? Colors.white54 : Colors.transparent,
                        ),
                        child: const Icon(Icons.camera_alt, color: Colors.white),
                      ),
                    ),
                    const SizedBox(width: 24),
                    IconButton(
                      tooltip: 'Switch camera',
                      onPressed: _cameras.length > 1 ? _switchCamera : null,
                      icon: Icon(Icons.switch_camera,
                          color: _cameras.length > 1 ? Colors.white : Colors.white38),
                    ),
                  ],
                ),
              ],
            ),
          );
        },
      );
    }

    // Friendly branded state: shown immediately while the plugin starts, and
    // kept as the fallback when permissions/hardware/web reject the camera.
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.camera_enhance, color: AppColors.primaryOrange, size: 64),
            const SizedBox(height: 12),
            const Text('UniqSnap',
                style: TextStyle(color: Colors.white, fontSize: 22, fontWeight: FontWeight.bold)),
            const SizedBox(height: 12),
            Text(
              _cameraError ?? 'Getting your camera ready…',
              textAlign: TextAlign.center,
              style: const TextStyle(color: Colors.white70),
            ),
            const SizedBox(height: 20),
            ElevatedButton.icon(
              onPressed: _pickFromGallery,
              icon: const Icon(Icons.photo_library),
              label: const Text('Pick from gallery'),
            ),
            const SizedBox(height: 4),
            TextButton.icon(
              onPressed: _cameraLoading ? null : _initCamera,
              icon: const Icon(Icons.refresh),
              label: const Text('Try camera again'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildPreview(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final composer = SingleChildScrollView(child: _composer());
        if (constraints.maxWidth >= 900) {
          return Row(
            children: [
              Expanded(child: Image.memory(_imageBytes!, fit: BoxFit.contain)),
              Container(width: 380, color: const Color(0xFF1C1C1E), child: composer),
            ],
          );
        }
        return Column(
          children: [
            Expanded(child: Image.memory(_imageBytes!, fit: BoxFit.contain)),
            Container(
              constraints: BoxConstraints(maxHeight: constraints.maxHeight * 0.55),
              color: const Color(0xFF1C1C1E),
              child: composer,
            ),
          ],
        );
      },
    );
  }

  Widget _composer() {
    return Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Original ${(_originalBytes / 1024).toStringAsFixed(0)} KB — compressed before upload',
            style: const TextStyle(color: Colors.grey, fontSize: 12),
          ),
          const SizedBox(height: 8),
          const Text(
            'Sharing to your university story feed. Everyone at your university can see it until it expires.',
            style: TextStyle(color: Colors.white70, fontSize: 12),
          ),
          if (_uploadProgress != null) ...[
            const SizedBox(height: 8),
            LinearProgressIndicator(value: _uploadProgress),
          ],
          const SizedBox(height: 12),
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
                  onPressed: _sending || _quotaExhausted ? null : _send,
                  icon: _sending
                      ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                      : const Icon(Icons.send),
                  label: Text(_quotaExhausted ? 'Limit reached' : 'Share snap'),
                ),
              ),
            ],
          ),
          if (_quotaExhausted)
            const Padding(
              padding: EdgeInsets.only(top: 8),
              child: Text(
                'You’ve used all snaps in this window. Try again in the next window.',
                style: TextStyle(color: Colors.orangeAccent, fontSize: 11),
              ),
            ),
        ],
      ),
    );
  }

  void _show(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
  }
}
