// lib/src/endpoints.dart
class Endpoints {
  static const String universities = '/universities';
  static String university(String id) => '/universities/$id';
  static const String services = '/services';
  static const String configApp = '/config/app';
  static const String foodVendors = '/api/food/vendors';
  static const String foodItems = '/api/food/items';
  static const String foodOrders = '/api/food/orders';
  static const String transportBookings = '/api/transport/bookings';
  static const String communityFeed = '/api/community/feed';
  static const String communityPosts = '/api/community/posts';
  static const String uniqsnap = '/api/uniqsnap';
  static const String uniqsnapInbox = '/api/uniqsnap/inbox';
  static const String notifications = '/api/notifications';
  static const String supportTickets = '/api/support/tickets';
  static const String me = '/api/me';
}
