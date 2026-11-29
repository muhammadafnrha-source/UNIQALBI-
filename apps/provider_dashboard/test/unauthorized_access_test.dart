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
    expect(payload.keys, containsAll(['title', 'description', 'priceMinor', 'currency', 'categoryId', 'imageUrl', 'available', 'serviceKey']));
    for (final forbidden in ['approvalStatus', 'status', 'providerId', 'vendorId', 'universityId', 'role', 'approved']) {
      expect(payload.containsKey(forbidden), isFalse, reason: '$forbidden must be Worker-owned');
    }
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
