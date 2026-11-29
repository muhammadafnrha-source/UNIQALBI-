import 'package:flutter/material.dart';
import 'package:uniqalbi_design_system/design_system.dart';
import 'package:uniqalbi_shared_models/shared_models.dart';

import '../api/worker_api_client.dart';
import '../domain/provider_policy.dart';
import 'provider_widgets.dart';

class ProviderProfileTab extends StatefulWidget {
  const ProviderProfileTab({
    super.key,
    required this.api,
    required this.profile,
    required this.displayName,
    required this.universityId,
    required this.categories,
  });

  final WorkerApiClient api;
  final ProviderProfile profile;
  final String displayName;
  final String universityId;
  final List<ProviderCategory> categories;

  @override
  State<ProviderProfileTab> createState() => _ProviderProfileTabState();
}

class _ProviderProfileTabState extends State<ProviderProfileTab> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _displayName;
  late final TextEditingController _phone;
  bool _saving = false;
  String? _error;
  String? _success;

  @override
  void initState() {
    super.initState();
    _displayName = TextEditingController(text: widget.displayName);
    _phone = TextEditingController(text: widget.profile.phone ?? '');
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
      _success = null;
    });
    try {
      await widget.api.patchMyProfile(<String, dynamic>{
        'displayName': _displayName.text.trim(),
        'phone': _phone.text.trim(),
      });
      if (mounted) setState(() => _success = 'Profile details saved.');
    } catch (error) {
      if (mounted) setState(() => _error = error is WorkerApiException ? error.message : 'Could not save profile.');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      padding: const EdgeInsets.all(20),
      child: ResponsiveContent(
        maxWidth: 620,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            GlassCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const Icon(Icons.verified, color: Colors.green),
                      const SizedBox(width: 8),
                      Text('Account approved', style: Theme.of(context).textTheme.titleMedium),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Text('Email: ${widget.profile.email}'),
                  const SizedBox(height: 6),
                  UniversityLabel(universityId: widget.universityId),
                  const SizedBox(height: 12),
                  const Text('Assigned categories', style: TextStyle(fontWeight: FontWeight.w700)),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [for (final category in widget.categories) Chip(label: Text(category.name), avatar: Icon(category.icon, size: 18))],
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),
            GlassCard(
              child: Form(
                key: _formKey,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const Text('Edit contact details', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
                    const SizedBox(height: 16),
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
                    const SizedBox(height: 8),
                    const Text(
                      'Role, approval status and category assignments are managed by administrators.',
                      style: TextStyle(fontSize: 12, color: Colors.grey),
                    ),
                    if (_error != null) ...[
                      const SizedBox(height: 10),
                      Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
                    ],
                    if (_success != null) ...[
                      const SizedBox(height: 10),
                      Text(_success!, style: const TextStyle(color: Colors.green)),
                    ],
                    const SizedBox(height: 16),
                    GlassButton(label: 'Save profile', icon: Icons.save, onPressed: _saving ? null : _save),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
