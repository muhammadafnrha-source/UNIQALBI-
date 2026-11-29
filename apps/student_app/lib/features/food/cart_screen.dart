import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:uniqalbi_design_system/design_system.dart';
import '../../services/cart_service.dart';
import '../../services/food_service.dart';

class CartScreen extends ConsumerWidget {
  const CartScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final cart = ref.watch(cartProvider);
    final total = ref.watch(cartTotalProvider);
    return Scaffold(
      appBar: const GlassAppBar(title: 'Cart'),
      body: cart.isEmpty
          ? const EmptyState(title: 'Your cart is empty', subtitle: 'Add some food to get started', icon: Icons.shopping_cart_outlined)
          : ListView.builder(
              padding: const EdgeInsets.all(16),
              itemCount: cart.length,
              itemBuilder: (_, i) {
                final c = cart[i];
                return GlassCard(child: ListTile(
                  title: Text(c.name),
                  subtitle: Text('LKR ${(c.unitPriceMinor / 100).toStringAsFixed(2)} x ${c.quantity}'),
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text('LKR ${(c.lineTotal / 100).toStringAsFixed(2)}', style: const TextStyle(fontWeight: FontWeight.w700, color: Color(0xFFFF6B00))),
                      IconButton(onPressed: () => ref.read(cartProvider.notifier).remove(c.foodItemId), icon: const Icon(Icons.delete_outline)),
                    ],
                  ),
                ));
              },
            ),
      bottomNavigationBar: cart.isEmpty ? null : Padding(
        padding: const EdgeInsets.all(16),
        child: GlassButton(label: 'Checkout • LKR ${(total / 100).toStringAsFixed(2)}', onPressed: () => _checkout(context, ref)),
      ),
    );
  }

  Future<void> _checkout(BuildContext context, WidgetRef ref) async {
    final cart = ref.read(cartProvider);
    final svc = ref.read(foodServiceProvider);
    try {
      final order = await svc.createOrder({
        'vendorId': cart.first.foodItemId, // simplified
        'universityId': 'uni-1',
        'items': cart.map((c) => {'foodItemId': c.foodItemId, 'quantity': c.quantity}).toList(),
        'paymentMethod': 'cash_on_collection',
      });
      ref.read(cartProvider.notifier).clear();
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Order created: ${order['id']}')));
        context.go('/orders');
      }
    } catch (e) {
      if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Checkout failed: $e')));
    }
  }
}
