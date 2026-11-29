// UniqSnap capture → compress → Worker upload. The camera has a responsive
// layout and always offers a gallery fallback when permission/hardware is
// unavailable. Inbox and viewing live in uniqsnap_inbox_screen.dart.
import 'dart:async';
import 'dart:typed_data';

import 'package:camera/camera.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';
import 'package:uniqalbi_design_system/design_system.dart';

import '../../services/realtime_providers.dart';
import '../../services/uniqsnap_service.dart';
import '../../utils/app_helpers.dart';
import '../../utils/media_compressor.dart';

class UniqSnapCameraScreen extends ConsumerStatefulWidget {
  const UniqSnapCameraScreen({super.key});

  @override
  ConsumerState<UniqSnapCameraScreen> createState() => _UniqSnapCameraScreenState();
}

class _UniqSnapCameraScreenState extends ConsumerState<UniqSnapCameraScreen> {
  CameraController? _controller;
  List<CameraDescription> _cameras = [];
  int _cameraIndex = 0;
  bool _initialized = false;
  bool _capturing = false;
  bool _sending = false;
  String? _cameraError;
  Uint8List? _imageBytes;
  int _originalBytes = 0;
  String _fallbackMimeType = 'image/jpeg';
  double? _uploadProgress;
  String? _recipientId;
  String _recipientLabel = '';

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
      if (_cameras.isEmpty) {
        if (mounted) setState(() => _cameraError = 'No camera found on this device.');
        return;
      }
      _cameraIndex = _cameraIndex.clamp(0, _cameras.length - 1);
      final controller = CameraController(_cameras[_cameraIndex], ResolutionPreset.medium, enableAudio: false);
      await controller.initialize();
      if (!mounted) {
        await controller.dispose();
        return;
      }
      setState(() {
        _controller?.dispose();
        _controller = controller;
        _initialized = true;
        _cameraError = null;
      });
    } catch (e) {
      // Permission denial, web restrictions and missing hardware all share the
      // same graceful fallback: the gallery picker below.
      if (mounted) setState(() => _cameraError = 'Camera unavailable: $e');
    }
  }

  Future<void> _switchCamera() async {
    if (_cameras.length < 2) return;
    _cameraIndex = (_cameraIndex + 1) % _cameras.length;
    setState(() => _initialized = false);
    await _initCamera();
  }

  Future<void> _loadRecents() async {
    try {
      final users = await ref.read(uniqsnapServiceProvider).recentRecipients();
      if (mounted) setState(() => _recent = users);
    } catch (_) {
      // Recents are optional; search and manual entry still work.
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
          _fallbackMimeType = 'image/jpeg';
        });
      }
    } catch (e) {
      if (mounted) _show('Capture failed: $e');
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
    } catch (e) {
      if (mounted) _show('Could not pick image: $e');
    }
  }

  void _onSearchChanged(String value) {
    _searchDebounce?.cancel();
    if (value.trim().length < 2) {
      setState(() => _searchResults = []);
      return;
    }
    _searchDebounce = Timer(const Duration(milliseconds: 300), () async {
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
      _show('Choose a recipient first.');
      return;
    }
    setState(() {
      _sending = true;
      _uploadProgress = 0;
    });
    try {
      final compressed = await mediaCompressor.compressImage(bytes);
      // Compression may keep original PNG/WebP bytes; sign and send their real
      // MIME type so the presigned PUT header matches upload-auth.
      final mimeType = imageMimeForBytes(compressed, fallback: _fallbackMimeType);
      final svc = ref.read(uniqsnapServiceProvider);
      final auth = await svc.requestUploadAuth(
        mediaType: 'photo',
        sizeBytes: compressed.length,
        recipientId: recipient,
        mimeType: mimeType,
      );
      await svc.uploadBytes(
        '${auth['uploadUrl']}',
        compressed,
        mimeType,
        onSendProgress: (sent, total) {
          if (mounted && total > 0) setState(() => _uploadProgress = sent / total);
        },
      );
      await svc.createSnap(
        snapId: '${auth['snapId']}',
        key: '${auth['key']}',
        recipientId: recipient,
        mediaType: 'photo',
        sizeBytes: compressed.length,
      );
      ref.invalidate(uniqsnapInboxStreamProvider);
      if (mounted) {
        setState(() {
          _imageBytes = null;
          _recipientId = null;
          _recipientLabel = '';
          _searchCtrl.clear();
          _searchResults = [];
        });
        _show('Snap sent (${(compressed.length / 1024).toStringAsFixed(0)} KB).');
      }
    } catch (e) {
      if (mounted) _show('Send failed: $e');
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
    _searchDebounce?.cancel();
    _searchCtrl.dispose();
    _controller?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final unread = ref.watch(uniqsnapInboxStreamProvider).value?.length ?? 0;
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
                tooltip: 'Inbox',
                onPressed: () => context.go('/uniqsnap/inbox'),
                icon: const Icon(Icons.inbox, color: Colors.white),
              ),
              if (unread > 0)
                Positioned(
                  right: 6,
                  top: 6,
                  child: CircleAvatar(
                    radius: 8,
                    backgroundColor: AppColors.primaryOrange,
                    child: Text('$unread', style: const TextStyle(color: Colors.white, fontSize: 9)),
                  ),
                ),
            ],
          ),
        ],
      ),
      body: _imageBytes != null ? _buildPreview(context) : _buildCamera(context),
    );
  }

  Widget _buildCamera(BuildContext context) {
    if (_initialized && _controller != null) {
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
                      aspectRatio: _controller!.value.aspectRatio,
                      child: CameraPreview(_controller!),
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
                      icon: Icon(Icons.switch_camera, color: _cameras.length > 1 ? Colors.white : Colors.white38),
                    ),
                  ],
                ),
                if (_cameraError != null)
                  Padding(
                    padding: const EdgeInsets.all(12),
                    child: Text(_cameraError!, style: const TextStyle(color: Colors.orange, fontSize: 11)),
                  ),
              ],
            ),
          );
        },
      );
    }
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.no_photography, color: Colors.white70, size: 56),
            const SizedBox(height: 16),
            Text(
              _cameraError ?? 'Initialising camera…',
              textAlign: TextAlign.center,
              style: const TextStyle(color: Colors.white),
            ),
            const SizedBox(height: 16),
            ElevatedButton.icon(
              onPressed: _pickFromGallery,
              icon: const Icon(Icons.photo_library),
              label: const Text('Pick from gallery'),
            ),
            TextButton(onPressed: _initCamera, child: const Text('Try camera again')),
          ],
        ),
      ),
    );
  }

  Widget _buildPreview(BuildContext context) {
    return SafeArea(
      child: LayoutBuilder(
        builder: (context, constraints) {
          final composer = SingleChildScrollView(child: _composer());
          if (constraints.maxWidth >= 900) {
            return Row(
              children: [
                Expanded(child: Image.memory(_imageBytes!, fit: BoxFit.contain)),
                Container(
                  width: 380,
                  color: const Color(0xFF1C1C1E),
                  child: composer,
                ),
              ],
            );
          }
          return Column(
            children: [
              Expanded(child: Image.memory(_imageBytes!, fit: BoxFit.contain)),
              Container(
                constraints: BoxConstraints(maxHeight: constraints.maxHeight * 0.48),
                color: const Color(0xFF1C1C1E),
                child: composer,
              ),
            ],
          );
        },
      ),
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
              height: 120,
              child: ListView.builder(
                itemCount: _searchResults.length,
                itemBuilder: (_, i) {
                  final user = _searchResults[i];
                  return ListTile(
                    dense: true,
                    title: Text(user.displayName, style: const TextStyle(color: Colors.white)),
                    subtitle: Text(user.email, style: const TextStyle(color: Colors.grey, fontSize: 11)),
                    selected: _recipientId == user.id,
                    onTap: () => _selectRecipient(user.id, user.displayName),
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
                  final user = _recent[i];
                  return ActionChip(
                    label: Text(user.displayName),
                    onPressed: () => _selectRecipient(user.id, user.displayName),
                  );
                },
              ),
            ),
          const SizedBox(height: 8),
          if (_recipientId != null)
            Text('To: $_recipientLabel', style: const TextStyle(color: Color(0xFFFF6B00), fontSize: 12)),
          if (_uploadProgress != null) ...[
            const SizedBox(height: 8),
            LinearProgressIndicator(value: _uploadProgress),
          ],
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
    );
  }

  void _selectRecipient(String id, String label) {
    setState(() {
      _recipientId = id;
      _recipientLabel = label;
      _searchCtrl.text = label;
      _searchResults = [];
    });
  }

  void _show(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
  }
}
