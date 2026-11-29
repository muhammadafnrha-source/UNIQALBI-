import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:uniqalbi_design_system/design_system.dart';
import 'package:uniqalbi_shared_models/shared_models.dart';

import '../api/worker_api_client.dart';
import 'provider_widgets.dart';

typedef ProviderSignIn = Future<void> Function(String email, String password);

class ProviderLoginScreen extends StatefulWidget {
  const ProviderLoginScreen({super.key, this.signIn, this.onSignedIn});

  /// Injectable for tests. Defaults to Firebase Email/Password Auth.
  final ProviderSignIn? signIn;
  final VoidCallback? onSignedIn;

  @override
  State<ProviderLoginScreen> createState() => _ProviderLoginScreenState();
}

class _ProviderLoginScreenState extends State<ProviderLoginScreen> {
  final _formKey = GlobalKey<FormState>();
  final _email = TextEditingController();
  final _password = TextEditingController();
  String? _error;
  bool _loading = false;

  @override
  void dispose() {
    _email.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final signIn = widget.signIn ??
          (email, password) async {
            await FirebaseAuth.instance.signInWithEmailAndPassword(email: email, password: password);
          };
      await signIn(_email.text.trim(), _password.text);
      if (mounted) widget.onSignedIn?.call();
    } catch (error) {
      if (mounted) setState(() => _error = 'Sign-in failed: ${_friendlyError(error)}');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: ResponsiveContent(
            maxWidth: 420,
            child: GlassCard(
              child: Form(
                key: _formKey,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Icon(Icons.storefront, size: 46, color: AppColors.primaryOrange),
                    const SizedBox(height: 12),
                    const Text(
                      'Provider Login',
                      style: TextStyle(fontSize: 24, fontWeight: FontWeight.w800, color: AppColors.primaryOrange),
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: 24),
                    TextFormField(
                      controller: _email,
                      keyboardType: TextInputType.emailAddress,
                      autofillHints: const [AutofillHints.email],
                      decoration: const InputDecoration(labelText: 'Email', border: OutlineInputBorder()),
                      validator: (value) {
                        final email = value?.trim() ?? '';
                        if (email.isEmpty) return 'Enter your email';
                        if (!RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(email)) return 'Enter a valid email';
                        return null;
                      },
                    ),
                    const SizedBox(height: 12),
                    TextFormField(
                      controller: _password,
                      obscureText: true,
                      autofillHints: const [AutofillHints.password],
                      decoration: const InputDecoration(labelText: 'Password', border: OutlineInputBorder()),
                      validator: (value) => (value == null || value.length < 6) ? 'Password must be at least 6 characters' : null,
                    ),
                    if (_error != null) ...[
                      const SizedBox(height: 12),
                      Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
                    ],
                    const SizedBox(height: 20),
                    GlassButton(
                      label: 'Sign In',
                      icon: _loading ? Icons.hourglass_top : Icons.login,
                      onPressed: _loading ? null : _submit,
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class ProviderMessageScreen extends StatelessWidget {
  const ProviderMessageScreen({
    super.key,
    required this.icon,
    required this.title,
    required this.message,
    required this.onSignOut,
    this.actions = const <Widget>[],
  });

  final IconData icon;
  final String title;
  final String message;
  final VoidCallback onSignOut;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: GlassAppBar(
        title: 'Provider Dashboard',
        actions: [
          IconButton(tooltip: 'Sign out', onPressed: onSignOut, icon: const Icon(Icons.logout)),
        ],
      ),
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: ResponsiveContent(
            maxWidth: 520,
            child: GlassCard(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(icon, size: 54, color: AppColors.primaryOrange),
                  const SizedBox(height: 16),
                  Text(title, textAlign: TextAlign.center, style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w700)),
                  const SizedBox(height: 12),
                  Text(message, textAlign: TextAlign.center),
                  if (actions.isNotEmpty) ...[
                    const SizedBox(height: 20),
                    ...actions,
                  ],
                  const SizedBox(height: 16),
                  TextButton.icon(onPressed: onSignOut, icon: const Icon(Icons.logout), label: const Text('Sign out')),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class ProviderUniversityOnboardingScreen extends StatefulWidget {
  const ProviderUniversityOnboardingScreen({
    super.key,
    required this.api,
    required this.onUpdated,
    required this.onSignOut,
    this.initialDisplayName = '',
    this.initialPhone = '',
  });

  final WorkerApiClient api;
  final VoidCallback onUpdated;
  final VoidCallback onSignOut;
  final String initialDisplayName;
  final String initialPhone;

  @override
  State<ProviderUniversityOnboardingScreen> createState() => _ProviderUniversityOnboardingScreenState();
}

class _ProviderUniversityOnboardingScreenState extends State<ProviderUniversityOnboardingScreen> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _displayName;
  late final TextEditingController _phone;
  String? _universityId;
  String? _error;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _displayName = TextEditingController(text: widget.initialDisplayName);
    _phone = TextEditingController(text: widget.initialPhone);
  }

  @override
  void dispose() {
    _displayName.dispose();
    _phone.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      // Both calls are Worker mutations with server-side validation.
      await widget.api.setMyUniversity(_universityId!);
      await widget.api.patchMyProfile(<String, dynamic>{
        'displayName': _displayName.text.trim(),
        'phone': _phone.text.trim(),
      });
      if (mounted) widget.onUpdated();
    } catch (error) {
      if (mounted) setState(() => _error = error is WorkerApiException ? error.message : 'Could not save your details.');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: GlassAppBar(
        title: 'Complete your profile',
        actions: [IconButton(tooltip: 'Sign out', onPressed: widget.onSignOut, icon: const Icon(Icons.logout))],
      ),
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: ResponsiveContent(
            maxWidth: 560,
            child: GlassCard(
              child: Form(
                key: _formKey,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const Text('Choose your university', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700)),
                    const SizedBox(height: 8),
                    const Text('Your university is verified by the server before it is saved.'),
                    const SizedBox(height: 20),
                    TextFormField(
                      controller: _displayName,
                      decoration: const InputDecoration(labelText: 'Display name', border: OutlineInputBorder()),
                      validator: (value) {
                        final name = value?.trim() ?? '';
                        if (name.isEmpty) return 'Enter your display name';
                        if (name.length > 80) return 'Use 80 characters or fewer';
                        return null;
                      },
                    ),
                    const SizedBox(height: 12),
                    TextFormField(
                      controller: _phone,
                      keyboardType: TextInputType.phone,
                      decoration: const InputDecoration(labelText: 'Phone', border: OutlineInputBorder()),
                      validator: (value) {
                        final phone = value?.trim() ?? '';
                        if (phone.isEmpty) return 'Enter your phone number';
                        if (!RegExp(r'^[+\d][\d\s()-]{6,19}$').hasMatch(phone)) return 'Enter a valid phone number';
                        return null;
                      },
                    ),
                    const SizedBox(height: 12),
                    StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
                      stream: FirebaseFirestore.instance.collection('universities').snapshots(),
                      builder: (context, snapshot) {
                        if (snapshot.hasError) {
                          return ErrorState(message: 'Universities unavailable: ${snapshot.error}');
                        }
                        if (!snapshot.hasData) return const Padding(padding: EdgeInsets.all(16), child: LoadingState());
                        final universities = snapshot.data!.docs
                            .map((d) => University.fromJson(<String, dynamic>{...d.data(), 'id': d.id}))
                            .where((u) => u.status == 'active')
                            .toList()
                          ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
                        if (universities.isEmpty) {
                          return const EmptyState(title: 'No universities available', icon: Icons.school_outlined);
                        }
                        return DropdownButtonFormField<String>(
                          value: _universityId,
                          isExpanded: true,
                          decoration: const InputDecoration(labelText: 'University', border: OutlineInputBorder()),
                          items: [
                            for (final university in universities)
                              DropdownMenuItem<String>(value: university.id, child: Text(university.name, overflow: TextOverflow.ellipsis)),
                          ],
                          onChanged: (value) => setState(() => _universityId = value),
                          validator: (value) => value == null || value.isEmpty ? 'Select your university' : null,
                        );
                      },
                    ),
                    if (_error != null) ...[
                      const SizedBox(height: 12),
                      Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
                    ],
                    const SizedBox(height: 20),
                    GlassButton(
                      label: 'Save details',
                      icon: Icons.save,
                      onPressed: _saving ? null : _save,
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

String _friendlyError(Object error) {
  if (error is FirebaseAuthException) return error.message ?? error.code;
  if (error is WorkerApiException) return error.message;
  return error.toString();
}
