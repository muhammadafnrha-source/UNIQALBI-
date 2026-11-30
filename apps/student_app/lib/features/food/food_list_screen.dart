// Food listings come from approved+available service_listings, filtered by the
// live meal categories. There is deliberately no "All" chip.
import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:uniqalbi_design_system/design_system.dart';
import 'package:uniqalbi_shared_models/shared_models.dart';

import '../../services/realtime_providers.dart';
import '../../utils/app_helpers.dart';
import '../university/university_providers.dart';

/// Price row shared by the food list and detail screens. The charged price is
/// always the effective price; the original is only shown when discounted.
class FoodPriceLabel extends StatelessWidget {
  const FoodPriceLabel({super.key, required this.listing});

  final ServiceListing listing;

  @override
  Widget build(BuildContext context) {
    final currency = listing.currency;
    String money(int minor) => '$currency ${(minor / 100).toStringAsFixed(2)}';
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (listing.hasOffer) ...[
          Text(
            money(listing.originalPriceMinor),
            style: const TextStyle(
              color: Colors.grey,
              decoration: TextDecoration.lineThrough,
              fontSize: 12,
            ),
          ),
          const SizedBox(width: 6),
        ],
        Text(
          money(listing.effectivePriceMinor),
          style: const TextStyle(color: Color(0xFFFF6B00), fontWeight: FontWeight.w700),
        ),
        if (listing.hasOffer) ...[
          const SizedBox(width: 6),
          const DecoratedBox(
            decoration: BoxDecoration(
              color: Color(0xFFFF6B00),
              borderRadius: BorderRadius.all(Radius.circular(6)),
            ),
            child: Padding(
              padding: EdgeInsets.symmetric(horizontal: 6, vertical: 2),
              child: Text(
                'Offer',
                style: TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.w700),
              ),
            ),
          ),
        ],
      ],
    );
  }
}

class FoodListScreen extends ConsumerStatefulWidget {
  const FoodListScreen({super.key});

  @override
  ConsumerState<FoodListScreen> createState() => _FoodListScreenState();
}

class _FoodListScreenState extends ConsumerState<FoodListScreen> {
  String? _categoryId;

  @override
  Widget build(BuildContext context) {
    final universityId = ref.watch(currentUserDocProvider).value?.data()?['universityId'] as String? ?? '';
    final categories = ref.watch(foodCategoriesStreamProvider);
    final selectedId = _categoryId;
    final listings = ref.watch(serviceListingsStreamProvider((
      serviceKey: selectedId == null ? '' : 'food',
      universityId: universityId,
    )));

    return Scaffold(
      appBar: GlassAppBar(
        title: 'Food Solutions',
        actions: [IconButton(onPressed: () => context.go('/cart'), icon: const Icon(Icons.shopping_cart))],
      ),
      body: Column(
        children: [
          categories.when(
            loading: () => const SizedBox(height: 64, child: LinearProgressIndicator()),
            error: (error, _) => Padding(
              padding: const EdgeInsets.all(12),
              child: Text('Could not load meal categories: $error'),
            ),
            data: (items) {
              if (items.isEmpty) {
                return const Padding(
                  padding: EdgeInsets.all(16),
                  child: Text('No meal categories are configured yet.'),
                );
              }
              final current = items.any((c) => c.id == selectedId) ? selectedId : items.first.id;
              if (current != selectedId) {
                // Schedule the initial selection instead of mutating during build.
                WidgetsBinding.instance.addPostFrameCallback((_) {
                  if (mounted) setState(() => _categoryId = current);
                });
              }
              return SizedBox(
                height: 56,
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                  separatorBuilder: (_, __) => const SizedBox(width: 8),
                  itemCount: items.length,
                  itemBuilder: (_, index) {
                    final category = items[index];
                    return ChoiceChip(
                      label: Text(category.name),
                      selected: category.id == current,
                      onSelected: (_) => setState(() => _categoryId = category.id),
                    );
                  },
                ),
              );
            },
          ),
          Expanded(
            child: universityId.isEmpty
                ? const EmptyState(
                    title: 'Choose your university',
                    subtitle: 'Food vendors are shown for your selected university.',
                    icon: Icons.school_outlined,
                  )
                : listings.when(
                    loading: () => const LoadingState(),
                    error: (error, _) => ErrorState(
                      message: 'Could not load food listings: $error',
                      onRetry: () => ref.invalidate(
                          serviceListingsStreamProvider((serviceKey: 'food', universityId: universityId))),
                    ),
                    data: (all) {
                      final currentId = _categoryId ?? '';
                      final category = categories.value?.where((c) => c.id == currentId).toList();
                      final keys = <String>{
                        currentId,
                        if (category != null && category.isNotEmpty) foodCategoryIdFor(category.first.key),
                      };
                      final visible = all.where((listing) => keys.contains(listing.categoryId)).toList();
                      if (visible.isEmpty) {
                        return const EmptyState(
                          title: 'No items in this category',
                          subtitle: 'Approved vendors will appear here automatically.',
                          icon: Icons.fastfood_outlined,
                        );
                      }
                      return LayoutBuilder(
                        builder: (context, constraints) {
                          final crossAxisCount = constraints.maxWidth >= 1000
                              ? 5
                              : constraints.maxWidth >= 640
                                  ? 4
                                  : 2;
                          return GridView.builder(
                            padding: const EdgeInsets.all(16),
                            gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                              crossAxisCount: crossAxisCount,
                              childAspectRatio: 0.76,
                              crossAxisSpacing: 12,
                              mainAxisSpacing: 12,
                            ),
                            itemCount: visible.length,
                            itemBuilder: (_, index) => _foodCard(context, visible[index]),
                          );
                        },
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }

  Widget _foodCard(BuildContext context, ServiceListing listing) {
    return GlassCard(
      padding: EdgeInsets.zero,
      child: InkWell(
        onTap: () => context.go('/food/${listing.id}'),
        borderRadius: BorderRadius.circular(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: listing.imageUrl.isEmpty
                  ? const Center(child: Icon(Icons.fastfood, size: 48, color: Colors.grey))
                  : CachedNetworkImage(
                      imageUrl: listing.imageUrl,
                      width: double.infinity,
                      fit: BoxFit.cover,
                      placeholder: (_, __) => Container(color: Colors.grey.shade200),
                      errorWidget: (_, __, ___) => const Center(child: Icon(Icons.fastfood, size: 48, color: Colors.grey)),
                    ),
            ),
            Padding(
              padding: const EdgeInsets.all(10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(listing.title, maxLines: 2, overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontWeight: FontWeight.w600)),
                  const SizedBox(height: 4),
                  FoodPriceLabel(listing: listing),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
