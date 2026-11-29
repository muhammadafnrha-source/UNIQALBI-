import 'package:flutter_test/flutter_test.dart';
import 'package:uniqalbi_shared_models/shared_models.dart';

void main() {
  group('platform v2 models', () {
    test('banner visibility respects status and university targeting', () {
      final all = BannerItem.fromJson({
        'id': 'b1',
        'title': 'All',
        'imageUrl': 'https://example.com/b.png',
        'universityIds': <String>[],
        'status': 'active',
      });
      final targeted = BannerItem.fromJson({
        'id': 'b2',
        'title': 'Uni',
        'imageUrl': 'https://example.com/c.png',
        'universityIds': ['u1'],
        'status': 'active',
      });

      expect(all.visibleTo('u2'), isTrue);
      expect(targeted.visibleTo('u1'), isTrue);
      expect(targeted.visibleTo('u2'), isFalse);
      expect(BannerItem.fromJson({'id': 'b3', 'title': 'off', 'imageUrl': 'x', 'status': 'inactive'}).visibleTo('u1'), isFalse);
    });

    test('announcement visibility respects publish window and target', () {
      final now = DateTime.now();
      final announcement = Announcement.fromJson({
        'id': 'a1',
        'title': 'Hello',
        'body': 'Body',
        'status': 'published',
        'universityIds': ['u1'],
        'publishedAt': now.subtract(const Duration(hours: 1)).toIso8601String(),
        'expiresAt': now.add(const Duration(hours: 1)).toIso8601String(),
      });
      expect(announcement.visibleTo('u1', now), isTrue);
      expect(announcement.visibleTo('u2', now), isFalse);
      expect(announcement.visibleTo('u1', now.add(const Duration(hours: 2))), isFalse);
    });

    test('service listing and notification parse safely', () {
      final listing = ServiceListing.fromJson({
        'id': 'l1',
        'serviceKey': 'food',
        'providerId': 'p1',
        'universityId': 'u1',
        'categoryId': 'lunch',
        'name': 'Rice',
        'priceMinor': 45000,
        'approvalStatus': 'approved',
        'available': true,
      });
      expect(listing.name, 'Rice');
      expect(listing.priceMinor, 45000);
      expect(listing.isApprovedAndAvailable, isTrue);

      final notification = AppNotification.fromJson({
        'id': 'n1',
        'title': 'Order',
        'body': 'Ready',
        'route': '/orders',
        'targetId': 'o1',
        'read': false,
      });
      expect(notification.route, '/orders');
      expect(notification.read, isFalse);
    });
  });
}
