// Verified healthcare providers and a Worker-backed appointment form.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uniqalbi_design_system/design_system.dart';

import '../../services/healthcare_service.dart';
import '../../services/worker_data.dart';
import '../../utils/app_helpers.dart';
import '../university/university_providers.dart';

class HealthcareScreen extends ConsumerStatefulWidget {
  const HealthcareScreen({super.key});

  @override
  ConsumerState<HealthcareScreen> createState() => _HealthcareScreenState();
}

class _HealthcareScreenState extends ConsumerState<HealthcareScreen> {
  bool _booking = false;

  @override
  Widget build(BuildContext context) {
    final providers = ref.watch(healthcareProvidersProvider);
    final universityId = ref.watch(currentUserDocProvider).value?.data()?['universityId'] as String? ?? '';

    return Scaffold(
      appBar: const GlassAppBar(title: 'Healthcare'),
      body: RefreshIndicator(
        onRefresh: () async => ref.invalidate(healthcareProvidersProvider),
        child: providers.when(
          loading: () => const LoadingState(),
          error: (error, _) => ErrorState(
            message: 'Could not load providers: $error',
            onRetry: () => ref.invalidate(healthcareProvidersProvider),
          ),
          data: (rows) {
            final items = workerDocs(rows);
            if (items.isEmpty) {
              return const EmptyState(
                title: 'No providers yet',
                subtitle: 'Healthcare directory will appear here',
                icon: Icons.local_hospital_outlined,
              );
            }
            return ListView.builder(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.all(16),
              itemCount: items.length,
              itemBuilder: (_, i) => _providerCard(items[i], universityId),
            );
          },
        ),
      ),
    );
  }

  Widget _providerCard(Map<String, dynamic> provider, String universityId) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: GlassCard(
        child: ListTile(
          leading: const Icon(Icons.local_hospital, color: Color(0xFFFF6B00)),
          title: Text('${provider['name'] ?? provider['displayName'] ?? 'Provider'}'),
          subtitle: Text(
            '${provider['type'] ?? provider['speciality'] ?? ''}'
            '${provider['address'] != null ? ' • ${provider['address']}' : ''}',
          ),
          trailing: _booking
              ? const SizedBox(width: 24, height: 24, child: CircularProgressIndicator(strokeWidth: 2))
              : ElevatedButton(
                  onPressed: () => _showAppointmentDialog(provider, universityId),
                  child: const Text('Book'),
                ),
        ),
      ),
    );
  }

  Future<void> _showAppointmentDialog(Map<String, dynamic> provider, String universityId) async {
    final tomorrow = DateTime.now().add(const Duration(days: 1));
    final dateCtrl = TextEditingController(text: _dateString(tomorrow));
    final timeCtrl = TextEditingController(text: '09:00');
    final notesCtrl = TextEditingController();
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text('Appointment with ${provider['name'] ?? provider['displayName'] ?? 'provider'}'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: dateCtrl,
                decoration: const InputDecoration(labelText: 'Date (YYYY-MM-DD)', border: OutlineInputBorder()),
                keyboardType: TextInputType.datetime,
              ),
              const SizedBox(height: 12),
              TextField(
                controller: timeCtrl,
                decoration: const InputDecoration(labelText: 'Time (HH:mm)', border: OutlineInputBorder()),
                keyboardType: TextInputType.datetime,
              ),
              const SizedBox(height: 12),
              TextField(
                controller: notesCtrl,
                maxLines: 3,
                maxLength: 500,
                decoration: const InputDecoration(labelText: 'Notes (optional)', border: OutlineInputBorder()),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: const Text('Cancel')),
          TextButton(onPressed: () => Navigator.pop(dialogContext, true), child: const Text('Request')),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    final scheduledAt = DateTime.tryParse('${dateCtrl.text.trim()} ${timeCtrl.text.trim()}:00');
    if (scheduledAt == null) {
      _show('Enter a valid date (YYYY-MM-DD) and time (HH:mm).');
      return;
    }
    setState(() => _booking = true);
    try {
      final result = await ref.read(healthcareServiceProvider).createAppointment(
            healthcareAppointmentPayload(
              providerId: '${provider['id'] ?? ''}',
              scheduledAt: scheduledAt,
              universityId: universityId,
              notes: notesCtrl.text,
            ),
          );
      if (mounted) {
        _show(result['queued'] == true
            ? 'Appointment queued — it will sync when you are back online.'
            : 'Appointment requested (${result['id'] ?? 'received'}).');
      }
    } catch (e) {
      if (mounted) _show('Could not request appointment: $e');
    } finally {
      if (mounted) setState(() => _booking = false);
    }
  }

  String _dateString(DateTime date) =>
      '${date.year.toString().padLeft(4, '0')}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}';

  void _show(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
  }
}
