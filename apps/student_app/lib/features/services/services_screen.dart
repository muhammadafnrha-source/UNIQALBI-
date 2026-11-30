// Dynamic service directory driven by the admin-managed service_categories.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:uniqalbi_design_system/design_system.dart';

import '../../services/realtime_providers.dart';
import '../../utils/app_helpers.dart';
import 'service_icons.dart';

class ServicesScreen extends ConsumerWidget {
  const ServicesScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final categories = ref.watch(serviceCategoriesStreamProvider);
    return Scaffold(
      appBar: const GlassAppBar(title: 'Services'),
      body: categories.when(
        loading: () => const LoadingState(),
        error: (error, _) => ErrorState(
          message: 'Could not load services: $error',
          onRetry: () => ref.invalidate(serviceCategoriesStreamProvider),
        ),
        data: (items) {
          if (items.isEmpty) {
            return const EmptyState(
              title: 'No services available yet',
              subtitle: 'Services added by the admin will appear here automatically.',
              icon: Icons.apps_outlined,
            );
          }
          return LayoutBuilder(
            builder: (context, constraints) {
              final crossAxisCount = constraints.maxWidth >= 1100
                  ? 5
                  : constraints.maxWidth >= 700
                      ? 4
                      : constraints.maxWidth >= 420
                          ? 3
                          : 2;
              return GridView.builder(
                padding: const EdgeInsets.all(16),
                gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: crossAxisCount,
                  crossAxisSpacing: 12,
                  mainAxisSpacing: 12,
                  childAspectRatio: 0.92,
                ),
                itemCount: items.length,
                itemBuilder: (_, index) {
                  final category = items[index];
                  return ServiceTile(
                    label: category.name,
                    icon: serviceIconForCategory(icon: category.icon, key: category.key),
                    onTap: () => context.go(serviceRouteFor(category.key)),
                  );
                },
              );
            },
          );
        },
      ),
    );
  }
}

class ServiceTile extends StatelessWidget {
  const ServiceTile({super.key, required this.label, required this.icon, required this.onTap});

  final String label;
  final IconData icon;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GlassCard(
      padding: const EdgeInsets.all(8),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(16),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 56,
              height: 56,
              decoration: BoxDecoration(
                color: AppColors.primaryOrange.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(16),
              ),
              child: Icon(icon, color: AppColors.primaryOrange),
            ),
            const SizedBox(height: 8),
            Text(label, textAlign: TextAlign.center, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
          ],
        ),
      ),
    );
  }
}
