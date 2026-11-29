// Cart checkout sends real listing/vendor/university ids to the Worker.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:uniqalbi_design_system/design_system.dart';

import '../../services/cart_service.dart';
import '../../services/food_service.dart';
import '../university/university_providers.dart';

class CartScreen extends ConsumerStatefulWidget {
  const CartScreen({super.key});

  @override
  ConsumerState<CartScreen> createState() => _CartScreenState();
}

class _CartScreenState extends ConsumerState<CartScreen> {
  bool _busy = false;

  @override
  Widget build(BuildContext context) {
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
                  subtitle: Text('${c.currency} ${(c.unitPriceMinor / 100).toStringAsFixed(2)} x ${c.quantity}'),
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text('${c.currency} ${(c.lineTotal / 100).toStringAsFixed(2)}',
                          style: const TextStyle(fontWeight: FontWeight.w700, color: Color(0xFFFF6B00))),
                      IconButton(
                        onPressed: _busy ? null : () => ref.read(cartProvider.notifier).remove(c.foodItemId),
                        icon: const Icon(Icons.delete_outline),
                      ),
                    ],
                  ),
                ));
              },
            ),
      bottomNavigationBar: cart.isEmpty
          ? null
          : SafeArea(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: _busy
                    ? const Center(child: CircularProgressIndicator())
                    : GlassButton(
                        label: 'Checkout • LKR ${(total / 100).toStringAsFixed(2)}',
                        onPressed: _checkout,
                      ),
              ),
            ),
    );
  }

  Future<void> _checkout() async {
    final cart = ref.read(cartProvider);
    if (cart.isEmpty) return;
    final universityId = ref.read(currentUserDocProvider).value?.data()?['universityId'] as String? ?? '';
    if (universityId.isEmpty) {
      _show('Select your university before checkout.');
      return;
    }
    final byVendor = <String, List<CartItem>>{};
    for (final item in cart) {
      if (item.vendorId.isEmpty) {
        _show('One or more items are missing a vendor. Please add them again.');
        return;
      }
      byVendor.putIfAbsent(item.vendorId, () => <CartItem>[]).add(item);
    }
    setState(() => _busy = true);
    try {
      final service = ref.read(foodServiceProvider);
      final ids = <String>[];
      for (final entry in byVendor.entries) {
        final order = await service.createOrder({
          'vendorId': entry.key,
          'universityId': universityId,
          'items': entry.value
              .map((c) => {'foodItemId': c.foodItemId, 'quantity': c.quantity})
              .toList(),
          'paymentMethod': 'cash_on_collection',
        });
        ids.add('${order['id'] ?? order['queueId'] ?? ''}');
      }
      ref.read(cartProvider.notifier).clear();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('Order${ids.length > 1 ? 's' : ''} created: ${ids.join(', ')}')));
        context.go('/orders');
      }
    } catch (e) {
      _show('Checkout failed: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _show(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
  }
}
