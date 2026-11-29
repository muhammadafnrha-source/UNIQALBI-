// apps/student_app/lib/features/university/university_selection_screen.dart
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:uniqalbi_design_system/design_system.dart';

import 'university_providers.dart';

class UniversitySelectionScreen extends ConsumerStatefulWidget {
  const UniversitySelectionScreen({super.key});

  @override
  ConsumerState<UniversitySelectionScreen> createState() =>
      _UniversitySelectionScreenState();
}

class _UniversitySelectionScreenState
    extends ConsumerState<UniversitySelectionScreen> {
  final _search = TextEditingController();
  String _query = '';
  String? _savingId;
  String? _error;

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> _select(String universityId, String name) async {
    if (FirebaseAuthUserCheck.isSignedIn(ref)) {
      setState(() {
        _savingId = universityId;
        _error = null;
      });
      try {
        await ref
            .read(universityRepositoryProvider)
            .selectUniversity(universityId);
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Selected $name')),
        );
        context.go('/home');
      } catch (e) {
        if (mounted) setState(() => _error = 'Could not save your university. Please try again.');
      } finally {
        if (mounted) setState(() => _savingId = null);
      }
      return;
    }
    if (mounted) {
      setState(() => _error = 'Sign in to select your university.');
    }
  }

  @override
  Widget build(BuildContext context) {
    final universities = ref.watch(universitiesStreamProvider);
    final userDoc = ref.watch(currentUserDocProvider);
    final selectedId = userDoc.value?.data()?['universityId'] as String?;
    final query = _query.trim().toLowerCase();

    return Scaffold(
      appBar: const GlassAppBar(title: 'Select University'),
      body: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            TextField(
              controller: _search,
              onChanged: (value) => setState(() => _query = value),
              decoration: const InputDecoration(
                labelText: 'Search universities',
                prefixIcon: Icon(Icons.search),
                border: OutlineInputBorder(),
              ),
            ),
            if (_error != null) ...[
              const SizedBox(height: 12),
              Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
            ],
            const SizedBox(height: 16),
            Expanded(
              child: universities.when(
                loading: () => const LoadingState(),
                error: (error, _) => ErrorState(
                  message: 'Could not load universities: $error',
                  onRetry: () => ref.invalidate(universitiesStreamProvider),
                ),
                data: (all) {
                  final visible = query.isEmpty
                      ? all
                      : all
                          .where((u) =>
                              u.name.toLowerCase().contains(query) ||
                              u.slug.toLowerCase().contains(query))
                          .toList();
                  if (visible.isEmpty) {
                    return EmptyState(
                      title: 'No universities found',
                      subtitle: query.isEmpty
                          ? 'Universities added by the admin will appear here automatically.'
                          : 'Try a different search.',
                      icon: Icons.school_outlined,
                    );
                  }
                  return ListView.separated(
                    itemCount: visible.length,
                    separatorBuilder: (_, __) => const SizedBox(height: 8),
                    itemBuilder: (context, index) {
                      final university = visible[index];
                      final isSelected = university.id == selectedId;
                      final isSaving = _savingId == university.id;
                      return GlassCard(
                        child: ListTile(
                          leading: CircleAvatar(
                            backgroundColor:
                                isSelected ? AppColors.primaryOrange : null,
                            child: isSelected
                                ? const Icon(Icons.check, color: Colors.white)
                                : const Icon(Icons.school_outlined),
                          ),
                          title: Text(university.name),
                          subtitle: Text(
                            university.slug.isEmpty
                                ? '${university.emailDomains.length} email domain(s)'
                                : university.slug,
                          ),
                          trailing: isSaving
                              ? const SizedBox(
                                  width: 20,
                                  height: 20,
                                  child: CircularProgressIndicator(strokeWidth: 2),
                                )
                              : const Icon(Icons.chevron_right),
                          onTap: isSaving
                              ? null
                              : () => _select(university.id, university.name),
                        ),
                      );
                    },
                  );
                },
              ),
            ),
            if (selectedId != null) ...[
              const SizedBox(height: 12),
              GlassButton(label: 'Continue', onPressed: () => context.go('/home')),
            ],
          ],
        ),
      ),
    );
  }
}

/// Small helper so the UI can explain that a selection requires sign-in.
class FirebaseAuthUserCheck {
  static bool isSignedIn(WidgetRef ref) {
    return ref.read(authUidProvider).value != null;
  }
}
