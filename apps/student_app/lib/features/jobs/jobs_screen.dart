// Approved jobs filtered by the student's university, with a real application
// form. Applying is a Worker write; no CV URL is invented by the client.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uniqalbi_design_system/design_system.dart';

import '../../services/jobs_service.dart';
import '../../services/worker_data.dart';
import '../university/university_providers.dart';

class JobsScreen extends ConsumerStatefulWidget {
  const JobsScreen({super.key});

  @override
  ConsumerState<JobsScreen> createState() => _JobsScreenState();
}

class _JobsScreenState extends ConsumerState<JobsScreen> {
  String? _category;
  String? _type;
  bool _applying = false;

  static const _categories = <String?>[null, 'engineering', 'business', 'design', 'marketing', 'other'];
  static const _types = <String?>[null, 'full_time', 'part_time', 'internship', 'casual'];

  @override
  Widget build(BuildContext context) {
    final universityId = ref.watch(currentUserDocProvider).value?.data()?['universityId'] as String? ?? '';
    final jobs = ref.watch(jobListingsProvider((
      universityId: universityId,
      category: _category,
      type: _type,
    )));

    return Scaffold(
      appBar: const GlassAppBar(title: 'Jobs & Opportunities'),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
            child: Row(
              children: [
                Expanded(
                  child: DropdownButtonFormField<String?>(
                    value: _category,
                    isExpanded: true,
                    decoration: const InputDecoration(labelText: 'Category', border: OutlineInputBorder()),
                    items: [
                      for (final category in _categories)
                        DropdownMenuItem(value: category, child: Text(category ?? 'All')),
                    ],
                    onChanged: (value) => setState(() => _category = value),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: DropdownButtonFormField<String?>(
                    value: _type,
                    isExpanded: true,
                    decoration: const InputDecoration(labelText: 'Type', border: OutlineInputBorder()),
                    items: [
                      for (final type in _types)
                        DropdownMenuItem(value: type, child: Text(type ?? 'All')),
                    ],
                    onChanged: (value) => setState(() => _type = value),
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            child: RefreshIndicator(
              onRefresh: () async => ref.invalidate(jobListingsProvider((
                universityId: universityId,
                category: _category,
                type: _type,
              ))),
              child: jobs.when(
                loading: () => const LoadingState(),
                error: (error, _) => ErrorState(
                  message: 'Could not load jobs: $error',
                  onRetry: () => ref.invalidate(jobListingsProvider((
                    universityId: universityId,
                    category: _category,
                    type: _type,
                  ))),
                ),
                data: (rows) {
                  final items = workerDocs(rows);
                  if (items.isEmpty) {
                    return const EmptyState(
                      title: 'No jobs yet',
                      subtitle: 'Opportunities will appear here',
                      icon: Icons.work_outline,
                    );
                  }
                  return ListView.builder(
                    physics: const AlwaysScrollableScrollPhysics(),
                    padding: const EdgeInsets.all(16),
                    itemCount: items.length,
                    itemBuilder: (_, i) => _jobCard(items[i]),
                  );
                },
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _jobCard(Map<String, dynamic> job) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: GlassCard(
        child: ListTile(
          leading: const Icon(Icons.work, color: Color(0xFFFF6B00)),
          title: Text('${job['title'] ?? 'Job'}'),
          subtitle: Text('${job['type'] ?? ''} • ${job['category'] ?? ''} • ${job['location'] ?? ''}'),
          trailing: _applying
              ? const SizedBox(width: 24, height: 24, child: CircularProgressIndicator(strokeWidth: 2))
              : ElevatedButton(
                  onPressed: () => _showApplyDialog(job),
                  child: const Text('Apply'),
                ),
        ),
      ),
    );
  }

  Future<void> _showApplyDialog(Map<String, dynamic> job) async {
    final cvCtrl = TextEditingController();
    final letterCtrl = TextEditingController();
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text('Apply for ${job['title'] ?? 'this job'}'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: cvCtrl,
                keyboardType: TextInputType.url,
                decoration: const InputDecoration(
                  labelText: 'CV URL (https://...)',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: letterCtrl,
                maxLines: 4,
                maxLength: 2000,
                decoration: const InputDecoration(labelText: 'Cover letter (optional)', border: OutlineInputBorder()),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: const Text('Cancel')),
          TextButton(onPressed: () => Navigator.pop(dialogContext, true), child: const Text('Submit')),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    final cvUrl = cvCtrl.text.trim();
    final uri = Uri.tryParse(cvUrl);
    if (uri == null || !(uri.isAbsolute) || !['http', 'https'].contains(uri.scheme)) {
      _show('Enter a valid http(s) URL for your CV.');
      return;
    }
    setState(() => _applying = true);
    try {
      final result = await ref.read(jobsServiceProvider).apply(
            '${job['id'] ?? ''}',
            cvUrl: cvUrl,
            coverLetter: letterCtrl.text,
          );
      if (mounted) {
        _show(result['queued'] == true
            ? 'Application queued — it will sync when you are back online.'
            : 'Application submitted (${result['id'] ?? 'received'}).');
      }
    } catch (e) {
      if (mounted) _show('Could not apply: $e');
    } finally {
      if (mounted) setState(() => _applying = false);
    }
  }

  void _show(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
  }
}
