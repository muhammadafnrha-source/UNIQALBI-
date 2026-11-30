// Live profile with real Worker/Auth actions and no static placeholder data.
import 'package:cached_network_image/cached_network_image.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';
import 'package:uniqalbi_authentication/authentication.dart';
import 'package:uniqalbi_design_system/design_system.dart';

import '../../app.dart';
import '../../services/notification_service.dart';
import '../../services/profile_repository.dart';
import '../../utils/app_helpers.dart';
import '../../utils/media_compressor.dart';
import '../university/university_providers.dart';

/// Thin seams around Firebase-backed services. Keeping them in the profile
/// feature lets tests exercise sign-out without initialising Firebase plugins.
abstract class ProfileAuthActions {
  Future<void> signOut();
}

class FirebaseProfileAuthActions implements ProfileAuthActions {
  FirebaseProfileAuthActions(this._ref);

  final Ref _ref;

  @override
  Future<void> signOut() => _ref.read(authServiceProvider).signOut();
}

final profileAuthActionsProvider = Provider<ProfileAuthActions>((ref) {
  return FirebaseProfileAuthActions(ref);
});

abstract class ProfileTopicCleanup {
  Future<void> clearUniversityTopic();
}

class FirebaseProfileTopicCleanup implements ProfileTopicCleanup {
  FirebaseProfileTopicCleanup(this._ref);

  final Ref _ref;

  @override
  Future<void> clearUniversityTopic() =>
      _ref.read(notificationServiceProvider).setUniversityTopic(null);
}

final profileTopicCleanupProvider = Provider<ProfileTopicCleanup>((ref) {
  return FirebaseProfileTopicCleanup(ref);
});

class ProfileScreen extends ConsumerStatefulWidget {
  const ProfileScreen({super.key});

  @override
  ConsumerState<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends ConsumerState<ProfileScreen> {
  bool _busy = false;
  double? _uploadProgress;

  @override
  Widget build(BuildContext context) {
    final uid = ref.watch(authUidProvider).value;
    final userDoc = ref.watch(currentUserDocProvider);
    final university = ref.watch(selectedUniversityProvider).value;
    final data = userDoc.value?.data() ?? const <String, dynamic>{};
    final name = '${data['displayName'] ?? ''}';
    final email = '${data['email'] ?? _authEmail() ?? ''}';
    final phone = '${data['phone'] ?? ''}';
    final photoUrl = data['photoUrl'] as String?;
    final themeMode = ref.watch(themeModeProvider);

    return Scaffold(
      appBar: const GlassAppBar(title: 'Profile'),
      body: userDoc.isLoading
          ? const LoadingState()
          : userDoc.hasError
              ? ErrorState(
                  message: 'Could not load profile: ${userDoc.error}',
                  onRetry: () => ref.invalidate(currentUserDocProvider),
                )
              : RefreshIndicator(
                  onRefresh: () async => ref.invalidate(currentUserDocProvider),
                  child: ListView(
                    physics: const AlwaysScrollableScrollPhysics(),
                    padding: const EdgeInsets.all(16),
                    children: [
                      GlassCard(
                        child: Padding(
                          padding: const EdgeInsets.all(16),
                          child: Row(
                            children: [
                              _avatar(photoUrl, name),
                              const SizedBox(width: 16),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(name.isEmpty ? 'Student' : name,
                                        style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 18)),
                                    const SizedBox(height: 4),
                                    Text(email, style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant)),
                                    if (phone.isNotEmpty) Text(phone, style: const TextStyle(fontSize: 12)),
                                    if (university != null) ...[
                                      const SizedBox(height: 4),
                                      Text(university.name, style: const TextStyle(fontSize: 12)),
                                    ],
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(height: 12),
                      GlassCard(
                        child: Column(
                          children: [
                            ListTile(
                              leading: const Icon(Icons.edit_outlined),
                              title: const Text('Edit display name'),
                              subtitle: Text(name.isEmpty ? 'Not set' : name),
                              onTap: onPressedSafe(() => _editProfile(name: name, phone: phone)),
                            ),
                            ListTile(
                              leading: const Icon(Icons.photo_camera_outlined),
                              title: const Text('Change photo'),
                              subtitle: _uploadProgress == null
                                  ? null
                                  : Text('Uploading ${(_uploadProgress! * 100).round()}%'),
                              onTap: _busy ? null : () => _changePhoto(uid),
                            ),
                            if (_uploadProgress != null)
                              Padding(
                                padding: const EdgeInsets.symmetric(horizontal: 16),
                                child: LinearProgressIndicator(value: _uploadProgress),
                              ),
                            if (photoUrl != null)
                              ListTile(
                                leading: const Icon(Icons.delete_outline),
                                title: const Text('Remove photo'),
                                onTap: _busy ? null : () => _removePhoto(),
                              ),
                            ListTile(
                              leading: const Icon(Icons.school_outlined),
                              title: const Text('Change university'),
                              onTap: () => context.go('/universities'),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 12),
                      GlassCard(
                        child: Column(
                          children: [
                            ListTile(
                              leading: const Icon(Icons.settings_outlined),
                              title: const Text('Settings'),
                              subtitle: const Text('Theme and notification preferences'),
                              onTap: () => _openSettings(themeMode),
                            ),
                            ListTile(
                              leading: const Icon(Icons.notifications_outlined),
                              title: const Text('Notifications'),
                              onTap: () => context.push('/notifications'),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 12),
                      GlassCard(
                        child: Semantics(
                          button: true,
                          enabled: !_busy,
                          child: ListTile(
                            key: const Key('profile-logout'),
                            enabled: !_busy,
                            leading: const Icon(Icons.logout, color: Colors.redAccent),
                            title: const Text('Sign out', style: TextStyle(color: Colors.redAccent)),
                            onTap: _busy ? null : _signOut,
                          ),
                        ),
                      ),
                      const SizedBox(height: 12),
                      GlassCard(
                        child: ListTile(
                          leading: const Icon(Icons.delete_forever_outlined),
                          title: const Text('Request account deletion'),
                          onTap: _busy ? null : _requestDeletion,
                        ),
                      ),
                    ],
                  ),
                ),
    );
  }

  VoidCallback? onPressedSafe(VoidCallback action) => _busy ? null : action;

  /// Auth is a fallback only; a plugin failure must not break profile rendering.
  String? _authEmail() {
    try {
      return FirebaseAuth.instance.currentUser?.email;
    } catch (_) {
      return null;
    }
  }

  Widget _avatar(String? photoUrl, String name) {
    if (photoUrl != null && photoUrl.isNotEmpty) {
      return ClipOval(
        child: CachedNetworkImage(
          imageUrl: photoUrl,
          width: 64,
          height: 64,
          fit: BoxFit.cover,
          placeholder: (_, __) => const CircleAvatar(radius: 32, child: Icon(Icons.person)),
          errorWidget: (_, __, ___) => CircleAvatar(radius: 32, child: Text(name.isEmpty ? '?' : name[0])),
        ),
      );
    }
    return CircleAvatar(radius: 32, child: Text(name.isEmpty ? '?' : name[0]));
  }

  Future<void> _editProfile({required String name, required String phone}) async {
    final nameCtrl = TextEditingController(text: name);
    final phoneCtrl = TextEditingController(text: phone);
    final saved = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Edit profile'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(controller: nameCtrl, decoration: const InputDecoration(labelText: 'Display name')),
            const SizedBox(height: 12),
            TextField(controller: phoneCtrl, decoration: const InputDecoration(labelText: 'Phone')),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: const Text('Cancel')),
          TextButton(onPressed: () => Navigator.pop(dialogContext, true), child: const Text('Save')),
        ],
      ),
    );
    if (saved != true || !mounted) return;
    final uid = ref.read(authUidProvider).value;
    if (uid == null) return;
    setState(() => _busy = true);
    try {
      final newName = nameCtrl.text.trim();
      if (newName.isNotEmpty && newName != FirebaseAuth.instance.currentUser?.displayName) {
        await FirebaseAuth.instance.currentUser?.updateDisplayName(newName);
        await FirebaseAuth.instance.currentUser?.reload();
      }
      await ref.read(profileRepositoryProvider).updateProfile(
            uid,
            displayName: newName.isEmpty ? null : newName,
            phone: phoneCtrl.text.trim(),
          );
      ref.invalidate(currentUserDocProvider);
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Profile updated')));
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Could not update profile: $e')));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _changePhoto(String? uid) async {
    if (uid == null) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Sign in again to change your photo')));
      return;
    }
    try {
      final picked = await ImagePicker().pickImage(source: ImageSource.gallery, imageQuality: 90);
      if (picked == null) return;
      final pickedBytes = await picked.readAsBytes();
      final fallbackMime = imageMimeForBytes(pickedBytes, fallback: picked.mimeType ?? 'image/jpeg');
      final bytes = await mediaCompressor.compressImage(pickedBytes, maxWidth: 512, maxHeight: 512);
      // The compressor can return the original PNG/WebP when re-encoding would
      // make it larger, so the Content-Type must match the bytes actually sent.
      final mimeType = imageMimeForBytes(bytes, fallback: fallbackMime);
      if (mounted) {
        setState(() {
          _busy = true;
          _uploadProgress = 0;
        });
      }
      final url = await ref.read(profileRepositoryProvider).uploadAvatar(
            uid,
            bytes,
            mimeType,
            onSendProgress: (sent, total) {
              if (mounted && total > 0) {
                setState(() => _uploadProgress = sent / total);
              }
            },
          );
      // Persist the Worker-issued public URL, never a signed/limited one.
      await ref.read(profileRepositoryProvider).updateProfile(uid, photoUrl: url);
      ref.invalidate(currentUserDocProvider);
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Photo updated')));
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Could not update photo: $e')));
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
          _uploadProgress = null;
        });
      }
    }
  }

  Future<void> _removePhoto() async {
    final uid = ref.read(authUidProvider).value;
    if (uid == null) return;
    setState(() => _busy = true);
    try {
      await ref.read(profileRepositoryProvider).updateProfile(uid, removePhoto: true);
      ref.invalidate(currentUserDocProvider);
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Photo removed')));
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Could not remove photo: $e')));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _openSettings(ThemeMode current) async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (sheetContext) => Consumer(
        builder: (context, ref, _) {
          final prefs = ref.watch(notificationPreferencesProvider);
          return Padding(
            padding: const EdgeInsets.all(20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Text('Settings', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
                const SizedBox(height: 12),
                SwitchListTile(
                  title: const Text('Dark theme'),
                  value: current == ThemeMode.dark,
                  onChanged: (value) => ref.read(themeModeProvider.notifier).state =
                      value ? ThemeMode.dark : ThemeMode.light,
                ),
                const Divider(),
                prefs.when(
                  loading: () => const Padding(padding: EdgeInsets.all(16), child: LinearProgressIndicator()),
                  error: (error, _) => Text('Preferences unavailable: $error'),
                  data: (p) => Column(
                    children: [
                      SwitchListTile(
                        title: const Text('Messages & snaps'),
                        value: p.messages,
                        onChanged: (value) => _setPreference(p.copyWith(messages: value)),
                      ),
                      SwitchListTile(
                        title: const Text('Orders & bookings'),
                        value: p.orders,
                        onChanged: (value) => _setPreference(p.copyWith(orders: value)),
                      ),
                      SwitchListTile(
                        title: const Text('Community activity'),
                        value: p.community,
                        onChanged: (value) => _setPreference(p.copyWith(community: value)),
                      ),
                      SwitchListTile(
                        title: const Text('System updates'),
                        value: p.system,
                        onChanged: (value) => _setPreference(p.copyWith(system: value)),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  Future<void> _setPreference(NotificationPreferences preferences) async {
    await ref.read(notificationPreferencesControllerProvider).update(preferences);
  }

  Future<void> _signOut() async {
    if (_busy) return;
    setState(() => _busy = true);

    // Every step is independently guarded. A failed topic cleanup (or even a
    // local sign-out failure) must never strand the user on the profile page.
    Object? failure;
    try {
      await ref.read(profileAuthActionsProvider).signOut();
    } catch (e) {
      failure = e;
    }
    try {
      await ref.read(profileTopicCleanupProvider).clearUniversityTopic();
    } catch (e) {
      failure ??= e;
    }
    _clearCachedSessionState();

    if (mounted) {
      if (failure != null) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Returned to sign in. Some cleanup could not finish.')),
        );
      }
      final router = GoRouter.maybeOf(context);
      router?.go('/login');
      router?.refresh();
    }
    if (mounted) setState(() => _busy = false);
  }

  void _clearCachedSessionState() {
    // Invalidating an overridden provider in a widget test is a no-op/error;
    // swallow it so navigation still wins over cleanup.
    try {
      ref.invalidate(authUidProvider);
    } catch (_) {}
    try {
      ref.invalidate(currentUserDocProvider);
    } catch (_) {}
    try {
      ref.invalidate(selectedUniversityProvider);
    } catch (_) {}
  }

  Future<void> _requestDeletion() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Request account deletion?'),
        content: const Text('Our support team will review the request before any data is removed.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: const Text('Cancel')),
          TextButton(onPressed: () => Navigator.pop(dialogContext, true), child: const Text('Request')),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() => _busy = true);
    try {
      await ref.read(profileRepositoryProvider).requestDeletion();
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Deletion request submitted')));
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Could not submit request: $e')));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }
}
