import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:uniqalbi_shared_models/shared_models.dart';
import 'package:uniqalbi_student_app/features/food/food_list_screen.dart';

void main() {
  test('offer price becomes the effective charge price', () {
    final listing = ServiceListing.fromJson(<String, dynamic>{
      'id': 'meal-1',
      'serviceKey': 'food',
      'providerId': 'provider-1',
      'universityId': 'uni-a',
      'title': 'Rice & curry',
      'priceMinor': 400,
      'originalPriceMinor': 500,
      'offerPriceMinor': 400,
      'currency': 'LKR',
      'ingredients': <dynamic>['rice', 'curry'],
      'allergens': <dynamic>['peanuts'],
      'variations': <dynamic>[
        <String, dynamic>{'name': 'Large', 'priceMinor': 600},
      ],
      'stock': 5,
      'prepTimeMinutes': 15,
      'mealSchedule': <dynamic>['lunch'],
    });

    expect(listing.originalPriceMinor, 500);
    expect(listing.offerPriceMinor, 400);
    expect(listing.priceMinor, 400);
    expect(listing.effectivePriceMinor, 400);
    expect(listing.hasOffer, isTrue);
    expect(listing.ingredients, <String>['rice', 'curry']);
    expect(listing.allergens, <String>['peanuts']);
    expect(listing.variations.single['name'], 'Large');
    expect(listing.stock, 5);
    expect(listing.prepTimeMinutes, 15);
    expect(listing.mealSchedule, <String>['lunch']);
  });

  test('listings without an offer charge the original price', () {
    final listing = ServiceListing.fromJson(<String, dynamic>{
      'id': 'meal-2',
      'serviceKey': 'food',
      'providerId': 'provider-1',
      'universityId': 'uni-a',
      'title': 'Noodles',
      'originalPriceMinor': 350,
    });
    expect(listing.hasOffer, isFalse);
    expect(listing.effectivePriceMinor, 350);
    expect(listing.priceMinor, 350);
  });

  testWidgets('price label strikes original and badges the offer', (tester) async {
    final listing = ServiceListing.fromJson(<String, dynamic>{
      'id': 'meal-3',
      'serviceKey': 'food',
      'providerId': 'provider-1',
      'universityId': 'uni-a',
      'title': 'Kottu',
      'priceMinor': 400,
      'originalPriceMinor': 500,
      'offerPriceMinor': 400,
      'currency': 'LKR',
    });

    await tester.pumpWidget(MaterialApp(
      home: Scaffold(body: FoodPriceLabel(listing: listing)),
    ));

    expect(find.text('LKR 5.00'), findsOneWidget);
    expect(
      tester.widget<Text>(find.text('LKR 5.00')).style?.decoration,
      TextDecoration.lineThrough,
    );
    expect(find.text('LKR 4.00'), findsOneWidget);
    expect(find.text('Offer'), findsOneWidget);
  });
}
