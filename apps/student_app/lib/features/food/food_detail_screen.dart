// Real listing detail from /food/:id with Worker-independent live Firestore
// reads and a real CartNotifier add.
import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uniqalbi_design_system/design_system.dart';
import 'package:uniqalbi_shared_models/shared_models.dart';

import '../../services/cart_service.dart';
import '../../services/realtime_providers.dart';

class FoodDetailScreen extends ConsumerStatefulWidget {
  final String id;
  const FoodDetailScreen({super.key, required this.id});

  @override
  ConsumerState<FoodDetailScreen> createState() => _FoodDetailScreenState();
}

class _FoodDetailScreenState extends ConsumerState<FoodDetailScreen> {
  int _qty = 1;

  @override
  Widget build(BuildContext context) {
    final listing = ref.watch(serviceListingDocProvider(widget.id));
    return Scaffold(
      appBar: const GlassAppBar(title: 'Food Detail'),
      body: listing.when(
        loading: () => const LoadingState(),
        error: (error, _) => ErrorState(
          message: 'Could not load item: $error',
          onRetry: () => ref.invalidate(serviceListingDocProvider(widget.id)),
        ),
        data: (item) {
          if (item == null) {
            return const EmptyState(
              title: 'Item unavailable',
              subtitle: 'This listing is no longer approved or available.',
              icon: Icons.fastfood_outlined,
            );
          }
          return _detail(context, item);
        },
      ),
    );
  }

  Widget _detail(BuildContext context, ServiceListing item) {
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(20),
          child: item.imageUrl.isEmpty
              ? Container(height: 220, color: Colors.grey.shade200,
                  child: const Center(child: Icon(Icons.fastfood, size: 80, color: Colors.grey)))
              : CachedNetworkImage(
                  imageUrl: item.imageUrl,
                  height: 220,
                  width: double.infinity,
                  fit: BoxFit.cover,
                  placeholder: (_, __) => Container(height: 220, color: Colors.grey.shade200),
                  errorWidget: (_, __, ___) => Container(height: 220, color: Colors.grey.shade200,
                      child: const Center(child: Icon(Icons.fastfood, size: 80, color: Colors.grey))),
                ),
        ),
        const SizedBox(height: 16),
        Text(item.title, style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w700)),
        const SizedBox(height: 4),
        Text('${item.currency} ${(item.priceMinor / 100).toStringAsFixed(2)}',
            style: const TextStyle(color: Color(0xFFFF6B00), fontWeight: FontWeight.w700, fontSize: 18)),
        const SizedBox(height: 8),
        Text(item.description.isEmpty ? 'No description provided.' : item.description,
            style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant)),
        const SizedBox(height: 16),
        Row(
          children: [
            IconButton(onPressed: () => setState(() => _qty = _qty > 1 ? _qty - 1 : 1),
                icon: const Icon(Icons.remove_circle_outline)),
            Text('$_qty', style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w600)),
            IconButton(onPressed: () => setState(() => _qty++), icon: const Icon(Icons.add_circle_outline)),
          ],
        ),
        const SizedBox(height: 16),
        GlassButton(
          label: 'Add to Cart',
          onPressed: () {
            ref.read(cartProvider.notifier).add(CartItem(
                  foodItemId: item.id,
                  name: item.title,
                  unitPriceMinor: item.priceMinor,
                  quantity: _qty,
                  vendorId: item.vendorId.isNotEmpty ? item.vendorId : item.providerId,
                  universityId: item.universityId,
                  currency: item.currency,
                ));
            ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('${item.title} added to cart')));
          },
        ),
      ],
    );
  }
}
