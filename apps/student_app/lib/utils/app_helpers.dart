// Pure helpers shared by screens and unit tests. No Firebase/UI dependencies.
import 'dart:math';

import 'package:flutter/material.dart';

String greetingFor(DateTime now, String? displayName) {
  final hour = now.hour;
  final String greeting;
  if (hour >= 5 && hour < 12) {
    greeting = 'Good Morning';
  } else if (hour >= 12 && hour < 17) {
    greeting = 'Good Afternoon';
  } else if (hour >= 17 && hour < 21) {
    greeting = 'Good Evening';
  } else {
    greeting = 'Good Night';
  }
  final name = displayName?.trim() ?? '';
  return name.isEmpty ? '$greeting, Student' : '$greeting, ${name.split(RegExp(r'\s+')).first}';
}

/// Contract v2: service category key -> student destination. Unknown active
/// keys deliberately fall through to the generic coming-soon screen.
String serviceRouteFor(String key) {
  switch (key.trim().toLowerCase()) {
    case 'food':
      return '/food';
    case 'transport':
      return '/transport';
    case 'accommodation':
    case 'housing':
      return '/accommodation';
    case 'healthcare':
    case 'health':
      return '/healthcare';
    case 'jobs':
      return '/jobs';
    case 'community':
      return '/community';
    case 'uniqsnap':
      return '/uniqsnap/camera';
    case 'kalbi_ai':
      return '/coming-soon/kalbi_ai';
    case 'drone_delivery':
      return '/coming-soon/drone_delivery';
    default:
      final safe = key.isEmpty ? 'unknown' : key;
      return '/coming-soon/$safe';
  }
}

IconData serviceIconFor(String key) {
  switch (key.trim().toLowerCase()) {
    case 'food':
      return Icons.restaurant_rounded;
    case 'transport':
      return Icons.directions_bus_rounded;
    case 'accommodation':
    case 'housing':
      return Icons.home_rounded;
    case 'healthcare':
    case 'health':
      return Icons.local_hospital_rounded;
    case 'jobs':
      return Icons.work_rounded;
    case 'community':
      return Icons.forum_rounded;
    case 'uniqsnap':
      return Icons.camera_alt_rounded;
    case 'kalbi_ai':
      return Icons.auto_awesome_rounded;
    case 'drone_delivery':
      return Icons.flight_rounded;
    default:
      return Icons.apps_rounded;
  }
}

/// Meal chip destination: food listings are queried by `categoryId`, never by
/// a synthetic "All" category (the contract deliberately has none).
String foodCategoryIdFor(String key) => key.trim().toLowerCase();

/// FCM topics may not contain whitespace, '#', '$', '&', '+' or '/'.
String universityTopicFor(String universityId) =>
    'university-${universityId.replaceAll(RegExp(r'[^a-zA-Z0-9_-]'), '')}';

/// Notification payloads can carry either an explicit app route or a
/// `notificationId` that the inbox can resolve. Unknown payloads go home.
Map<String, String> notificationRoute(Map<String, dynamic> data) {
  final route = (data['route'] as String?)?.trim() ?? '';
  final id = (data['notificationId'] as String?)?.trim() ??
      (data['notification_id'] as String?)?.trim() ??
      '';
  if (route.isNotEmpty && route.startsWith('/')) {
    return {'route': route, 'notificationId': id};
  }
  if (id.isNotEmpty) return {'route': '/notifications', 'notificationId': id};
  return {'route': '/home', 'notificationId': ''};
}

/// Notification payloads are untrusted. Only navigate to routes that actually
/// exist in the Student router; an arbitrary path can throw a GoRouter error.
const _allowedNotificationRoutes = <String>{
  '/home',
  '/services',
  '/notifications',
  '/food',
  '/cart',
  '/orders',
  '/transport',
  '/accommodation',
  '/healthcare',
  '/jobs',
  '/community',
  '/uniqsnap/camera',
  '/uniqsnap/inbox',
  '/profile',
};

bool isAllowedNotificationRoute(String route) {
  final path = Uri.tryParse(route)?.path ?? '';
  if (_allowedNotificationRoutes.contains(path)) return true;
  if (RegExp(r'^/food/[A-Za-z0-9_-]+$').hasMatch(path)) return true;
  if (RegExp(r'^/coming-soon/[A-Za-z0-9_-]+$').hasMatch(path)) return true;
  return false;
}

/// Strict upload prefixes from the contract. The Worker validates the uid and
/// university, and requires a UUID filename; the client never invents a public
/// URL itself.
final RegExp _uploadIdPattern = RegExp(r'^[A-Za-z0-9_-]{1,128}$');
final RegExp _uploadUuidV4Pattern = RegExp(
  r'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$',
);

/// Worker IDs match `[A-Za-z0-9_-]{1,128}`; strip anything else rather than
/// creating a key the Worker will reject.
String uploadIdPart(String value) =>
    value.trim().replaceAll(RegExp(r'[^A-Za-z0-9_-]'), '');

/// RFC 4122 v4 UUID generated with a cryptographically secure source. No extra
/// package is needed for the 16 random bytes required by the format.
String newUploadUuid() {
  final random = Random.secure();
  String hex(int count) => List<int>.generate(count, (_) => random.nextInt(16))
      .map((digit) => digit.toRadixString(16))
      .join();
  return '${hex(8)}-${hex(4)}-4${hex(3)}-'
      '${(random.nextInt(4) + 8).toRadixString(16)}${hex(3)}-${hex(12)}';
}

bool isUploadUuidV4(String value) => _uploadUuidV4Pattern.hasMatch(value.toLowerCase());

bool isUploadIdPartValid(String value) => _uploadIdPattern.hasMatch(value);

String profileUploadKey(String uid, String extension) =>
    'profiles/${uploadIdPart(uid)}/${newUploadUuid()}.${extension.toLowerCase()}';

String communityUploadKey(String universityId, String uid, String extension) =>
    'community/${uploadIdPart(universityId)}/${uploadIdPart(uid)}/'
    '${newUploadUuid()}.${extension.toLowerCase()}';

/// Only stable URLs returned by the Worker may be persisted. Signed URLs are
/// never returned by `/api/storage/upload-auth` for public buckets.
String? uploadPublicUrl(Object? payload) {
  if (payload is! Map) return null;
  final value = payload['publicUrl'];
  if (value is! String) return null;
  final url = value.trim();
  return url.isEmpty ? null : url;
}

String? uploadUrlFrom(Object? payload) {
  if (payload is! Map) return null;
  final value = payload['uploadUrl'];
  if (value is! String) return null;
  final url = value.trim();
  return url.isEmpty ? null : url;
}

/// Firestore returns `mediaUrls` as a list of dynamic values; keep only valid
/// non-empty URL strings so a corrupt document cannot crash the feed.
List<String> mediaUrlsFrom(Object? value) {
  if (value is! Iterable) return const <String>[];
  return value
      .map((entry) => entry is String ? entry.trim() : '')
      .where((entry) => entry.isNotEmpty)
      .toList(growable: false);
}

/// Compression may return the original bytes (e.g. a small PNG), so the upload
/// Content-Type must be derived from the bytes that are actually sent.
String imageMimeForBytes(List<int> bytes, {String fallback = 'image/jpeg'}) {
  if (bytes.length >= 3 && bytes[0] == 0xFF && bytes[1] == 0xD8 && bytes[2] == 0xFF) {
    return 'image/jpeg';
  }
  if (bytes.length >= 8 &&
      bytes[0] == 0x89 &&
      bytes[1] == 0x50 &&
      bytes[2] == 0x4E &&
      bytes[3] == 0x47 &&
      bytes[4] == 0x0D &&
      bytes[5] == 0x0A &&
      bytes[6] == 0x1A &&
      bytes[7] == 0x0A) {
    return 'image/png';
  }
  if (bytes.length >= 12 &&
      bytes[0] == 0x52 &&
      bytes[1] == 0x49 &&
      bytes[2] == 0x46 &&
      bytes[3] == 0x46 &&
      bytes[8] == 0x57 &&
      bytes[9] == 0x45 &&
      bytes[10] == 0x42 &&
      bytes[11] == 0x50) {
    return 'image/webp';
  }
  return fallback;
}

String extensionForMime(String mime) {
  switch (mime.toLowerCase().split(';').first.trim()) {
    case 'image/png':
      return 'png';
    case 'image/webp':
      return 'webp';
    default:
      return 'jpg';
  }
}

/// Declarative descriptor for the same-university feed query. Kept pure so
/// tests can assert that no cross-university feed can be requested by the UI.
Map<String, Object> communityScopeFor(String universityId) => <String, Object>{
      'collection': 'community_posts',
      'field': 'universityId',
      'value': universityId,
      'status': 'published',
    };

// Worker payload builders. They are deliberately pure: every field the Worker
// validates (ids, university scope, sizes) is assembled here so the forms
// cannot accidentally submit placeholder or cross-university values.
/// Parses the seat numbers entered in the booking form. Empty/invalid tokens
/// are ignored so the Worker always receives integers within its 1–10 range.
List<int> parseSeatNumbers(String raw, {int maxSeats = 10}) {
  final seats = <int>{};
  for (final token in raw.split(RegExp(r'[^\d]+'))) {
    if (token.isEmpty) continue;
    final seat = int.tryParse(token);
    if (seat != null && seat >= 1 && seat <= maxSeats) seats.add(seat);
  }
  final result = seats.toList()..sort();
  return result.length > maxSeats ? result.sublist(0, maxSeats) : result;
}

Map<String, dynamic> transportBookingPayload({
  required String scheduleId,
  required List<int> seats,
  required String universityId,
}) =>
    <String, dynamic>{
      'scheduleId': scheduleId.trim(),
      'seats': seats.where((seat) => seat > 0).toList(),
      'universityId': universityId.trim(),
    };

Map<String, dynamic> accommodationRequestPayload({
  required String listingId,
  required String message,
}) =>
    <String, dynamic>{
      'listingId': listingId.trim(),
      'message': message.trim(),
    };

Map<String, dynamic> healthcareAppointmentPayload({
  required String providerId,
  required DateTime scheduledAt,
  required String universityId,
  String notes = '',
}) =>
    <String, dynamic>{
      'providerId': providerId.trim(),
      'universityId': universityId.trim(),
      'scheduledAt': scheduledAt.toUtc().toIso8601String(),
      'notes': notes.trim(),
    };

Map<String, dynamic> jobApplicationPayload({
  required String jobId,
  required String cvUrl,
  String coverLetter = '',
}) =>
    <String, dynamic>{
      'jobId': jobId.trim(),
      'cvUrl': cvUrl.trim(),
      'coverLetter': coverLetter.trim(),
    };

Map<String, dynamic> waitlistPayload({
  required String serviceKey,
  required String email,
}) =>
    <String, dynamic>{
      'serviceKey': serviceKey.trim(),
      'email': email.trim().toLowerCase(),
    };

/// UniqSnap metadata only: a snap is hidden as soon as it is consumed or
/// expired. Media URLs are never cached in Firestore.
bool uniqSnapVisible(Map<String, dynamic> snap, DateTime now) {
  final status = snap['status'] as String?;
  if (status == 'viewed' || status == 'deleted' || status == 'expired') return false;
  final expires = parseSnapDate(snap['expiresAt']);
  return expires == null || expires.isAfter(now);
}

DateTime? parseSnapDate(Object? value) {
  if (value is DateTime) return value;
  if (value is String) return DateTime.tryParse(value);
  try {
    final dynamic converted = value;
    final date = converted?.toDate?.call() ?? converted?.toDateTime?.call();
    if (date is DateTime) return date;
    if (date is String) return DateTime.tryParse(date);
  } catch (_) {
    return null;
  }
  return null;
}

const List<String> reportReasons = <String>[
  'inappropriate',
  'harassment',
  'spam',
  'misinformation',
  'other',
];
