import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uniqalbi_design_system/design_system.dart';

import '../../services/food_service.dart';
import '../../services/worker_data.dart';

class OrdersScreen extends ConsumerWidget {
  const OrdersScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final svc = ref.watch(foodServiceProvider);
    return Scaffold(
      appBar: const GlassAppBar(title: 'My Orders'),
      body: FutureBuilder<List<Map<String, dynamic>>>(
        future: svc.getOrders(),
        builder: (ctx, snap) {
          if (snap.connectionState == ConnectionState.waiting) return const LoadingState();
          if (snap.hasError) return ErrorState(message: '${snap.error}');
          final orders = workerDocs(snap.data);
          if (orders.isEmpty) {
            return const EmptyState(
              title: 'No orders yet',
              subtitle: 'Your order history will appear here',
              icon: Icons.receipt_long_outlined,
            );
          }
          return ListView.builder(
            padding: const EdgeInsets.all(16),
            itemCount: orders.length,
            itemBuilder: (_, i) {
              final order = orders[i];
              final id = '${order['id'] ?? ''}';
              final status = '${order['status'] ?? 'pending'}';
              return GlassCard(child: ListTile(
                title: Text('Order #${id.length > 8 ? id.substring(0, 8) : id}'),
                subtitle: Text('Status: $status • LKR ${(workerMinor(order['totalMinor']) / 100).toStringAsFixed(2)}'),
                trailing: Text(status, style: const TextStyle(color: Color(0xFFFF6B00), fontWeight: FontWeight.w600)),
              ));
            },
          );
        },
      ),
    );
  }
}
