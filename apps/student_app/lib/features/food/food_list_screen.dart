import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:uniqalbi_design_system/design_system.dart';
import '../../services/food_service.dart';

class FoodListScreen extends ConsumerStatefulWidget {
  const FoodListScreen({super.key});
  @override
  ConsumerState<FoodListScreen> createState() => _FoodListScreenState();
}

class _FoodListScreenState extends ConsumerState<FoodListScreen> {
  @override
  Widget build(BuildContext context) {
    final svc = ref.watch(foodServiceProvider);
    return Scaffold(
      appBar: GlassAppBar(
        title: 'Food Solutions',
        actions: [IconButton(onPressed: () => context.go('/cart'), icon: const Icon(Icons.shopping_cart))],
      ),
      body: FutureBuilder<List<Map<String, dynamic>>>(
        future: svc.getItems(),
        builder: (ctx, snap) {
          if (snap.connectionState == ConnectionState.waiting) return const LoadingState();
          if (snap.hasError) return ErrorState(message: '${snap.error}');
          final items = snap.data ?? [];
          if (items.isEmpty) return const EmptyState(title: 'No food items', subtitle: 'Check back later', icon: Icons.fastfood_outlined);
          return GridView.builder(
            padding: const EdgeInsets.all(16),
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount: 2, childAspectRatio: 0.72, crossAxisSpacing: 12, mainAxisSpacing: 12),
            itemCount: items.length,
            itemBuilder: (_, i) {
              final item = items[i];
              final name = item['name'] ?? 'Item';
              final price = int.tryParse('${item['priceMinor'] ?? 0}') ?? 0;
              return GlassCard(
                padding: EdgeInsets.zero,
                child: InkWell(
                  onTap: () => context.go('/food/${item['id']}'),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(child: Container(decoration: BoxDecoration(color: Colors.grey.shade200, borderRadius: const BorderRadius.vertical(top: Radius.circular(20))), child: const Center(child: Icon(Icons.fastfood, size: 48, color: Colors.grey)))),
                      Padding(
                        padding: const EdgeInsets.all(10),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(name.toString(), style: const TextStyle(fontWeight: FontWeight.w600)),
                            const SizedBox(height: 4),
                            Text('LKR ${(price / 100).toStringAsFixed(2)}', style: const TextStyle(color: Color(0xFFFF6B00), fontWeight: FontWeight.w700)),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              );
            },
          );
        },
      ),
    );
  }
}
