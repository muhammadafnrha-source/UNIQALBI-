// Dynamic coming-soon page with a Worker-backed waitlist write.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uniqalbi_design_system/design_system.dart';

import '../../services/coming_soon_service.dart';
import '../university/university_providers.dart';

class ComingSoonScreen extends ConsumerStatefulWidget {
  final String serviceKey;
  const ComingSoonScreen({super.key, required this.serviceKey});

  @override
  ConsumerState<ComingSoonScreen> createState() => _ComingSoonScreenState();
}

class _ComingSoonScreenState extends ConsumerState<ComingSoonScreen> {
  bool _joining = false;
  bool _joined = false;

  @override
  Widget build(BuildContext context) {
    final page = ref.watch(comingSoonPageProvider(widget.serviceKey));
    // Worker/Firestore values are dynamic; toString keeps malformed payloads
    // from throwing a cast before `when` can render a proper state.
    final email = ref.watch(currentUserDocProvider).value?.data()?['email']?.toString() ?? '';
    final title = page.value?['title']?.toString() ?? _fallbackTitle;
    final description = page.value?['description']?.toString() ?? 'Coming soon';
    final enabled = page.value?['enabled'] != false;

    return Scaffold(
      appBar: GlassAppBar(title: title),
      body: page.when(
        loading: () => const LoadingState(),
        error: (error, _) => ErrorState(
          message: 'Could not load details: $error',
          onRetry: () => ref.invalidate(comingSoonPageProvider(widget.serviceKey)),
        ),
        data: (_) => Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(32),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 520),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(_isKalbi ? Icons.auto_awesome : Icons.flight, size: 80, color: const Color(0xFFFF6B00)),
                  const SizedBox(height: 16),
                  Text(title, style: const TextStyle(fontSize: 26, fontWeight: FontWeight.w800), textAlign: TextAlign.center),
                  const SizedBox(height: 8),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                    decoration: BoxDecoration(color: const Color(0xFFFF6B00), borderRadius: BorderRadius.circular(999)),
                    child: const Text('COMING SOON', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w700, fontSize: 12)),
                  ),
                  const SizedBox(height: 16),
                  Text(description, textAlign: TextAlign.center, style: const TextStyle(color: Colors.grey)),
                  const SizedBox(height: 24),
                  if (!enabled)
                    const Text('This service is not accepting waitlist sign-ups yet.', textAlign: TextAlign.center)
                  else if (_joining)
                    const CircularProgressIndicator()
                  else
                    GlassButton(
                      label: _joined ? 'You are on the list' : 'Notify Me',
                      onPressed: _joined ? null : () => _showWaitlistDialog(email),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  bool get _isKalbi => widget.serviceKey == 'kalbi_ai';

  String get _fallbackTitle {
    final key = widget.serviceKey;
    if (key.isEmpty) return 'Coming Soon';
    return key.split('_').map((word) => word.isEmpty ? word : word[0].toUpperCase() + word.substring(1)).join(' ');
  }

  Future<void> _showWaitlistDialog(String initialEmail) async {
    final emailCtrl = TextEditingController(text: initialEmail);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Join the waitlist'),
        content: TextField(
          controller: emailCtrl,
          keyboardType: TextInputType.emailAddress,
          decoration: const InputDecoration(labelText: 'Email', border: OutlineInputBorder()),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: const Text('Cancel')),
          TextButton(onPressed: () => Navigator.pop(dialogContext, true), child: const Text('Join')),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    final email = emailCtrl.text.trim();
    if (!email.contains('@')) {
      _show('Enter a valid email address.');
      return;
    }
    setState(() => _joining = true);
    try {
      final result = await ref.read(comingSoonServiceProvider).joinWaitlist(
            serviceKey: widget.serviceKey,
            email: email,
          );
      if (mounted) {
        setState(() => _joined = true);
        _show(result['queued'] == true
            ? 'You are on the list — it will sync when you are back online.'
            : 'You are on the list. We will email you when it launches.');
      }
    } catch (e) {
      if (mounted) _show('Could not join waitlist: $e');
    } finally {
      if (mounted) setState(() => _joining = false);
    }
  }

  void _show(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
  }
}
