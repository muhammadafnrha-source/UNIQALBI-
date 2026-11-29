import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uniqalbi_design_system/design_system.dart';
import '../../services/jobs_service.dart';

class JobsScreen extends ConsumerStatefulWidget {
  const JobsScreen({super.key});
  @override
  ConsumerState<JobsScreen> createState() => _JobsScreenState();
}

class _JobsScreenState extends ConsumerState<JobsScreen> {
  bool _applying = false;
  @override
  Widget build(BuildContext context) {
    final svc = ref.watch(jobsServiceProvider);
    return Scaffold(
      appBar: const GlassAppBar(title: 'Jobs & Opportunities'),
      body: FutureBuilder<List<Map<String, dynamic>>>(
        future: svc.getJobs(),
        builder: (ctx, snap) {
          if (snap.connectionState == ConnectionState.waiting) return const LoadingState();
          if (snap.hasError) return ErrorState(message: '${snap.error}');
          final items = snap.data ?? [];
          if (items.isEmpty) return const EmptyState(title: 'No jobs yet', subtitle: 'Opportunities will appear here', icon: Icons.work_outline);
          return ListView.builder(
            padding: const EdgeInsets.all(16),
            itemCount: items.length,
            itemBuilder: (_, i) {
              final j = items[i];
              return GlassCard(child: ListTile(
                leading: const Icon(Icons.work, color: Color(0xFFFF6B00)),
                title: Text(j['title'] ?? 'Job'),
                subtitle: Text('${j['type'] ?? ''} • ${j['category'] ?? ''}'),
                trailing: _applying ? const SizedBox(width: 24, height: 24, child: CircularProgressIndicator(strokeWidth: 2)) : ElevatedButton(
                  onPressed: () async {
                    setState(() => _applying = true);
                    try {
                      final a = await svc.apply(j['id']?.toString() ?? '', cvUrl: 'https://example.com/cv.pdf');
                      if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Applied: ${a['id']}')));
                    } catch (e) {
                      if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Failed: $e')));
                    } finally {
                      if (mounted) setState(() => _applying = false);
                    }
                  },
                  child: const Text('Apply'),
                ),
              ));
            },
          );
        },
      ),
    );
  }
}
