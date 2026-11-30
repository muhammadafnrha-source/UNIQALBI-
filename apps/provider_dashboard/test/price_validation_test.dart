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

    test('caps prices at 100000000 minor units', () {
      expect(validatePriceInput('1000000.00'), isNull);
      expect(validatePriceInput('1000000.01'), 'Price is too large');
      expect(validatePriceInput('1000001'), 'Price is too large');
    });

    test('offer price is optional but must be positive and not exceed original', () {
      expect(validateOfferPriceInput('', '100.00'), isNull);
      expect(validateOfferPriceInput('80.00', '100.00'), isNull);
      expect(validateOfferPriceInput('100.00', '100.00'), isNull);
      expect(validateOfferPriceInput('101.00', '100.00'), 'Offer price cannot exceed original price');
      expect(validateOfferPriceInput('0', '100.00'), 'Price must be greater than zero');
      expect(validateOfferPriceInput('80.00', ''), 'Enter a valid price');
    });

    test('formats minor units for display', () {
      expect(formatPrice(125050), 'LKR 1250.50');
      expect(formatPrice(400, currency: 'USD'), 'USD 4.00');
    });
  });
}
