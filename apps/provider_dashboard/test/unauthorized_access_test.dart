import 'package:flutter_test/flutter_test.dart';
import 'package:uniqalbi_shared_models/shared_models.dart';
import 'package:uniqalbi_provider_dashboard/domain/provider_policy.dart';

void main() {
  ServiceListing listing({
    required String id,
    required String serviceKey,
    String approvalStatus = 'approved',
  }) {
    return ServiceListing(
      id: id,
      serviceKey: serviceKey,
      providerId: 'provider-a',
      universityId: 'uni-1',
      title: 'Listing $id',
      priceMinor: 1000,
      approvalStatus: approvalStatus,
    );
  }

  test('listings outside assigned categories are filtered out', () {
    final food = resolveAssignedCategories(['food'], const [
      <String, dynamic>{'id': 'food', 'key': 'food', 'name': 'Food', 'status': 'active'},
    ]);
    final listings = [
      listing(id: '1', serviceKey: 'food'),
      listing(id: '2', serviceKey: 'jobs'),
      listing(id: '3', serviceKey: 'accommodation'),
    ];
    final visible = filterListingsForCategories(listings, food);
    expect(visible.map((item) => item.id), ['1']);
  });

  test('housing alias matches accommodation listings', () {
    final housing = resolveAssignedCategories(['housing'], const [
      <String, dynamic>{'id': 'housing', 'key': 'housing', 'name': 'Housing', 'status': 'active'},
    ]);
    final visible = filterListingsForCategories([
      listing(id: 'room', serviceKey: 'accommodation'),
      listing(id: 'meal', serviceKey: 'food'),
    ], housing);
    expect(visible.map((item) => item.id), ['room']);
  });

  test('a provider with no assigned categories sees no listings', () {
    expect(filterListingsForCategories([listing(id: '1', serviceKey: 'food')], const []), isEmpty);
  });

  test('listing payload never contains moderation or ownership fields', () {
    final payload = ListingDraft(
      serviceKey: 'food',
      title: 'Meal',
      description: 'Desc',
      priceMinor: 500,
      currency: 'LKR',
      categoryId: 'lunch',
      imageUrl: 'https://example.com/meal.jpg',
      available: true,
    ).toPayload();
    expect(payload.keys, containsAll([
      'title', 'description', 'priceMinor', 'originalPriceMinor',
      'currency', 'categoryId', 'imageUrl', 'available', 'serviceKey',
    ]));
    expect(payload['priceMinor'], 500);
    expect(payload['originalPriceMinor'], 500);
    expect(payload.containsKey('offerPriceMinor'), isFalse);
    for (final forbidden in ['approvalStatus', 'status', 'providerId', 'vendorId', 'universityId', 'role', 'approved']) {
      expect(payload.containsKey(forbidden), isFalse, reason: '$forbidden must be Worker-owned');
    }
  });

  test('offer price and food details are sent without universityId', () {
    final payload = ListingDraft(
      serviceKey: 'food',
      title: 'Meal',
      description: 'Desc',
      priceMinor: 400,
      originalPriceMinor: 500,
      offerPriceMinor: 400,
      currency: 'LKR',
      categoryId: 'meal-cat-1',
      imageUrl: '',
      available: true,
      ingredients: const <String>['rice', 'lentils'],
      allergens: const <String>['peanuts'],
      variations: const <Map<String, dynamic>>[
        <String, dynamic>{'name': 'Large', 'priceMinor': 600},
      ],
      addons: const <Map<String, dynamic>>[],
      stock: 12,
      prepTimeMinutes: 15,
      mealSchedule: const <String>['lunch'],
    ).toPayload();
    expect(payload['originalPriceMinor'], 500);
    expect(payload['offerPriceMinor'], 400);
    expect(payload['priceMinor'], 400);
    expect(payload['categoryId'], 'meal-cat-1');
    expect(payload['ingredients'], <String>['rice', 'lentils']);
    expect(payload['allergens'], <String>['peanuts']);
    expect(payload['stock'], 12);
    expect(payload['prepTimeMinutes'], 15);
    expect(payload['mealSchedule'], <String>['lunch']);
    expect(payload['variations'], <dynamic>[
      <String, dynamic>{'name': 'Large', 'priceMinor': 600},
    ]);
    expect(payload.containsKey('universityId'), isFalse);
  });

  test('resolved category id comes from the Firestore document id', () {
    final categories = resolveAssignedCategories(['housing'], const [
      <String, dynamic>{
        'id': 'service-cat-42',
        'key': 'housing',
        'name': 'Housing',
        'status': 'active',
      },
    ]);
    expect(categories.single.id, 'service-cat-42');
    expect(categories.single.key, 'accommodation');
  });

  test('serviceCategoryIds from the provider profile resolve to real documents', () {
    final categories = resolveAssignedCategories(
      const <String>[],
      const <Map<String, dynamic>>[
        <String, dynamic>{
          'id': 'cat-food-1',
          'key': 'food',
          'name': 'Campus Food',
          'status': 'active',
        },
        <String, dynamic>{
          'id': 'cat-jobs-1',
          'key': 'jobs',
          'name': 'Campus Jobs',
          'status': 'active',
        },
      ],
      assignedCategoryIds: const <String>['cat-food-1'],
    );
    expect(categories, hasLength(1));
    expect(categories.single.key, 'food');
    expect(categories.single.id, 'cat-food-1');
    expect(categories.single.name, 'Campus Food');
  });

  test('unknown assignment ids do not add categories', () {
    final categories = resolveAssignedCategories(
      const <String>[],
      const <Map<String, dynamic>>[
        <String, dynamic>{'id': 'cat-food-1', 'key': 'food', 'name': 'Food', 'status': 'active'},
      ],
      assignedCategoryIds: const <String>['not-a-category'],
    );
    expect(categories, isEmpty);
  });

  test('provider gate carries serviceCategoryIds for order and listing scope', () {
    final result = evaluateProviderAccess(
      uid: 'p1',
      claims: const <String, dynamic>{'role': 'provider', 'universityId': 'uni-1'},
      userDoc: const <String, dynamic>{'role': 'provider', 'universityId': 'uni-1'},
      providerDoc: const <String, dynamic>{
        'status': 'active',
        'approved': true,
        'universityId': 'uni-1',
        'serviceCategoryKeys': <String>[],
        'serviceCategoryIds': <String>['cat-food-1'],
      },
    );
    expect(result.state, ProviderAccessState.active);
    expect(result.assignedCategoryKeys, isEmpty);
    expect(result.assignedCategoryIds, <String>['cat-food-1']);
  });

  test('admin claims cannot pass the provider gate', () {
    final result = evaluateProviderAccess(
      uid: 'uid-admin',
      claims: const <String, dynamic>{'role': 'platform_admin', 'universityId': 'uni-1'},
      userDoc: const <String, dynamic>{'role': 'platform_admin', 'universityId': 'uni-1'},
      providerDoc: const <String, dynamic>{'status': 'active', 'approved': true, 'universityId': 'uni-1'},
    );
    expect(result.state, ProviderAccessState.unauthorized);
    expect(result.isActive, isFalse);
  });
}
