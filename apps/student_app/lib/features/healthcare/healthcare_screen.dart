import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uniqalbi_design_system/design_system.dart';
import '../../services/healthcare_service.dart';

class HealthcareScreen extends ConsumerStatefulWidget {
  const HealthcareScreen({super.key});
  @override
  ConsumerState<HealthcareScreen> createState() => _HealthcareScreenState();
}

class _HealthcareScreenState extends ConsumerState<HealthcareScreen> {
  bool _booking = false;
  @override
  Widget build(BuildContext context) {
    final svc = ref.watch(healthcareServiceProvider);
    return Scaffold(
      appBar: const GlassAppBar(title: 'Healthcare'),
      body: FutureBuilder<List<Map<String, dynamic>>>(
        future: svc.getProviders(),
        builder: (ctx, snap) {
          if (snap.connectionState == ConnectionState.waiting) return const LoadingState();
          if (snap.hasError) return ErrorState(message: '${snap.error}');
          final items = snap.data ?? [];
          if (items.isEmpty) return const EmptyState(title: 'No providers yet', subtitle: 'Healthcare directory will appear here', icon: Icons.local_hospital_outlined);
          return ListView.builder(
            padding: const EdgeInsets.all(16),
            itemCount: items.length,
            itemBuilder: (_, i) {
              final p = items[i];
              return GlassCard(child: ListTile(
                leading: const Icon(Icons.local_hospital, color: Color(0xFFFF6B00)),
                title: Text(p['name'] ?? 'Provider'),
                subtitle: Text('${p['type'] ?? ''}'),
                trailing: _booking ? const SizedBox(width: 24, height: 24, child: CircularProgressIndicator(strokeWidth: 2)) : ElevatedButton(
                  onPressed: () async {
                    setState(() => _booking = true);
                    try {
                      final a = await svc.createAppointment({'providerId': p['id'], 'scheduledAt': DateTime.now().add(const Duration(days: 1)).toIso8601String()});
                      if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Appointment requested: ${a['id']}')));
                    } catch (e) {
                      if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Failed: $e')));
                    } finally {
                      if (mounted) setState(() => _booking = false);
                    }
                  },
                  child: const Text('Book'),
                ),
              ));
            },
          );
        },
      ),
    );
  }
}
