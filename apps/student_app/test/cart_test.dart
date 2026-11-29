// apps/student_app/test/cart_test.dart
import 'package:flutter_test/flutter_test.dart';
import 'package:uniqalbi_student_app/services/cart_service.dart';

void main() {
  group('CartNotifier', () {
    test('starts empty', () {
      final cart = CartNotifier();
      expect(cart.state, isEmpty);
      expect(cart.totalMinor, 0);
    });
    test('add item', () {
      final cart = CartNotifier();
      cart.add(CartItem(foodItemId: '1', name: 'Rice', unitPriceMinor: 10000));
      expect(cart.state.length, 1);
      expect(cart.totalMinor, 10000);
    });
    test('add same item increments quantity', () {
      final cart = CartNotifier();
      cart.add(CartItem(foodItemId: '1', name: 'Rice', unitPriceMinor: 10000));
      cart.add(CartItem(foodItemId: '1', name: 'Rice', unitPriceMinor: 10000));
      expect(cart.state.length, 1);
      expect(cart.state.first.quantity, 2);
      expect(cart.totalMinor, 20000);
    });
    test('remove item', () {
      final cart = CartNotifier();
      cart.add(CartItem(foodItemId: '1', name: 'Rice', unitPriceMinor: 10000));
      cart.remove('1');
      expect(cart.state, isEmpty);
    });
    test('clear cart', () {
      final cart = CartNotifier();
      cart.add(CartItem(foodItemId: '1', name: 'Rice', unitPriceMinor: 10000));
      cart.clear();
      expect(cart.state, isEmpty);
    });
  });
}
