// apps/student_app/lib/services/cart_service.dart
import 'package:flutter_riverpod/flutter_riverpod.dart';

class CartItem {
  /// [foodItemId] is the real service_listings/{id} document id.
  final String foodItemId;
  final String name;
  final int unitPriceMinor;
  int quantity;

  /// Real vendor/listing provider id and university from the listing document.
  final String vendorId;
  final String universityId;
  final String currency;

  CartItem({
    required this.foodItemId,
    required this.name,
    required this.unitPriceMinor,
    this.quantity = 1,
    this.vendorId = '',
    this.universityId = '',
    this.currency = 'LKR',
  });

  int get lineTotal => unitPriceMinor * quantity;
}

class CartNotifier extends StateNotifier<List<CartItem>> {
  CartNotifier() : super([]);

  void add(CartItem item) {
    final idx = state.indexWhere((c) => c.foodItemId == item.foodItemId);
    if (idx >= 0) {
      state = [...state]..[idx].quantity += item.quantity;
    } else {
      state = [...state, item];
    }
  }

  void remove(String foodItemId) => state = state.where((c) => c.foodItemId != foodItemId).toList();

  void updateQty(String foodItemId, int qty) {
    if (qty < 1) {
      remove(foodItemId);
      return;
    }
    state = state.map((c) => c.foodItemId == foodItemId ? (c..quantity = qty) : c).toList();
  }

  void clear() => state = [];
  int get totalMinor => state.fold(0, (s, c) => s + c.lineTotal);
}

final cartProvider = StateNotifierProvider<CartNotifier, List<CartItem>>((ref) => CartNotifier());
final cartTotalProvider = Provider<int>((ref) => ref.watch(cartProvider).fold(0, (s, c) => s + c.lineTotal));
