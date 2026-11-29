import 'package:flutter_test/flutter_test.dart';
import 'package:uniqalbi_provider_dashboard/domain/provider_policy.dart';

void main() {
  group('price validation', () {
    test('converts major units to integer minor units', () {
      expect(parsePriceToMinor('1250.50'), 125050);
      expect(parsePriceToMinor('4'), 400);
      expect(parsePriceToMinor('0.05'), 5);
      expect(parsePriceToMinor('1,299.99'), 129999);
    });

    test('rejects invalid, zero and over-precise prices', () {
      expect(validatePriceInput(''), 'Enter a price');
      expect(validatePriceInput('0'), 'Price must be greater than zero');
      expect(validatePriceInput('-4'), isNotNull);
      expect(validatePriceInput('4.999'), isNotNull);
      expect(validatePriceInput('abc'), isNotNull);
      expect(parsePriceToMinor('12.345'), isNull);
    });

    test('accepts a valid positive price', () {
      expect(validatePriceInput('125.50'), isNull);
    });

    test('formats minor units for display', () {
      expect(formatPrice(125050), 'LKR 1250.50');
      expect(formatPrice(400, currency: 'USD'), 'USD 4.00');
    });
  });
}
