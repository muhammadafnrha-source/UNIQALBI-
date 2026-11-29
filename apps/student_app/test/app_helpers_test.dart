// Pure contract-helper tests: no Firebase or widget setup required.
import 'package:flutter_test/flutter_test.dart';
import 'package:uniqalbi_student_app/services/notification_repository.dart';
import 'package:uniqalbi_student_app/services/worker_data.dart';
import 'package:uniqalbi_student_app/utils/app_helpers.dart';

void main() {
  group('greetingFor', () {
    test('uses the first name and the local time of day', () {
      expect(greetingFor(DateTime(2026, 1, 1, 8), 'Ada Lovelace'), 'Good Morning, Ada');
      expect(greetingFor(DateTime(2026, 1, 1, 13), '  '), 'Good Afternoon, Student');
      expect(greetingFor(DateTime(2026, 1, 1, 19), null), 'Good Evening, Student');
      expect(greetingFor(DateTime(2026, 1, 1, 23), 'Grace'), 'Good Night, Grace');
    });
  });

  group('service routing', () {
    test('maps every supported category key to its contract route', () {
      expect(serviceRouteFor('food'), '/food');
      expect(serviceRouteFor('transport'), '/transport');
      expect(serviceRouteFor('housing'), '/accommodation');
      expect(serviceRouteFor('health'), '/healthcare');
      expect(serviceRouteFor('jobs'), '/jobs');
      expect(serviceRouteFor('community'), '/community');
      expect(serviceRouteFor('uniqsnap'), '/uniqsnap/camera');
      expect(serviceRouteFor('kalbi_ai'), '/coming-soon/kalbi_ai');
      expect(serviceRouteFor('drone_delivery'), '/coming-soon/drone_delivery');
    });

    test('unknown active keys fall through to coming soon', () {
      expect(serviceRouteFor('new_service'), '/coming-soon/new_service');
      expect(serviceRouteFor(''), '/coming-soon/unknown');
    });

    test('meal chips use the real category id/key, never an All category', () {
      expect(foodCategoryIdFor('Breakfast'), 'breakfast');
      expect(foodCategoryIdFor(' evening_snacks '), 'evening_snacks');
    });
  });

  test('FCM topics are sanitised', () {
    expect(universityTopicFor('Uni 1#/A'), 'university-Uni1A');
  });

  group('notification payloads', () {
    test('explicit route wins; notification id opens the inbox', () {
      expect(notificationRoute({'route': '/community'})['route'], '/community');
      final byId = notificationRoute({'notificationId': 'n-1'});
      expect(byId['route'], '/notifications');
      expect(byId['notificationId'], 'n-1');
      expect(notificationRoute({})['route'], '/home');
    });

    test('notification navigation only accepts known student routes', () {
      expect(isAllowedNotificationRoute('/orders'), isTrue);
      expect(isAllowedNotificationRoute('/food/lunch-1'), isTrue);
      expect(isAllowedNotificationRoute('/coming-soon/kalbi_ai'), isTrue);
      expect(isAllowedNotificationRoute('/admin/providers'), isFalse);
      expect(isAllowedNotificationRoute('https://evil.example/'), isFalse);
      expect(isAllowedNotificationRoute('not a route'), isFalse);
    });

    test('REST notification documents are flattened before mapping', () {
      final doc = workerDoc({
        'name': 'projects/p/databases/(default)/documents/notifications/n-1',
        'fields': {
          'title': {'stringValue': 'Order ready'},
          'body': {'stringValue': 'Collect it at the counter'},
          'type': {'stringValue': 'order'},
          'route': {'stringValue': '/orders'},
          'read': {'booleanValue': false},
          'createdAt': {'timestampValue': '2026-01-01T10:00:00Z'},
        },
      });
      final notification = appNotificationFromWorker(doc);
      expect(notification.id, 'n-1');
      expect(notification.title, 'Order ready');
      expect(notification.route, '/orders');
      expect(notification.read, isFalse);
      expect(notification.createdAt, DateTime.utc(2026, 1, 1, 10));
    });
  });

  group('worker documents', () {
    test('flattens REST values and keeps flat payloads unchanged', () {
      final doc = workerDoc({
        'fields': {
          'priceMinor': {'integerValue': '1250'},
          'available': {'booleanValue': true},
          'seats': {'arrayValue': {'values': [{'integerValue': '2'}]}},
          'meta': {'mapValue': {'fields': {'key': {'stringValue': 'v'}}}},
        },
      });
      expect(workerMinor(doc['priceMinor']), 1250);
      expect(doc['available'], isTrue);
      expect(doc['seats'], [2]);
      expect(doc['meta'], {'key': 'v'});

      expect(workerDoc({'id': 'flat-1', 'title': 'Already flat'})['title'], 'Already flat');
      expect(workerDocs(['not-a-map']), isEmpty);
    });
  });

  test('community scope is university-only and published', () {
    expect(communityScopeFor('uni-42'), {
      'collection': 'community_posts',
      'field': 'universityId',
      'value': 'uni-42',
      'status': 'published',
    });
  });

  group('upload key helpers', () {
    final uuidV4Pattern = RegExp(
      r'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$',
    );

    test('profile keys use an exact secure UUID v4 filename', () {
      final key = profileUploadKey('user-123', 'JPG');
      final segments = key.split('/');
      expect(segments, hasLength(3));
      expect(segments[0], 'profiles');
      expect(segments[1], 'user-123');
      expect(segments.last, endsWith('.jpg'));
      final filename = segments.last.substring(0, segments.last.length - 4);
      expect(uuidV4Pattern.hasMatch(filename), isTrue, reason: key);
      expect(isUploadUuidV4(filename), isTrue);
      expect(isUploadIdPartValid(segments[1]), isTrue);
    });

    test('community keys carry the university and uid before the UUID', () {
      final key = communityUploadKey('uni-42', 'user-123', 'png');
      final segments = key.split('/');
      expect(segments, hasLength(4));
      expect(segments.take(3).toList(), ['community', 'uni-42', 'user-123']);
      expect(segments.last, endsWith('.png'));
      expect(isUploadUuidV4(segments.last.substring(0, segments.last.length - 4)), isTrue);
      expect(communityUploadKey('uni/42!', 'user 123', 'jpg'),
          startsWith('community/uni42/user123/'));
    });

    test('generated UUIDs are v4, lowercase and not reused', () {
      final first = newUploadUuid();
      final second = newUploadUuid();
      expect(uuidV4Pattern.hasMatch(first), isTrue);
      expect(uuidV4Pattern.hasMatch(second), isTrue);
      expect(first, isNot(second));
    });

    test('upload response helpers prefer stable Worker URLs', () {
      const publicUrl = 'https://cdn.example.test/profiles/user-123/a.jpg';
      expect(
        uploadPublicUrl({'data': {'publicUrl': publicUrl}}),
        isNull,
      );
      expect(uploadPublicUrl({'publicUrl': '  $publicUrl  '}), publicUrl);
      expect(uploadPublicUrl({'publicUrl': '?signature=abc'}), '?signature=abc');
      expect(uploadPublicUrl({'publicUrl': null}), isNull);
      expect(uploadUrlFrom({'uploadUrl': 'https://r2.example.test/put'}),
          'https://r2.example.test/put');
    });

    test('media URLs tolerate Firestore lists and ignore empty entries', () {
      expect(mediaUrlsFrom([' https://cdn/a.jpg ', '', null, 42]), [
        'https://cdn/a.jpg',
      ]);
      expect(mediaUrlsFrom('not-a-list'), isEmpty);
    });

    test('MIME detection reflects the bytes actually uploaded', () {
      expect(imageMimeForBytes(<int>[0xFF, 0xD8, 0xFF, 0xE0]), 'image/jpeg');
      expect(
        imageMimeForBytes(<int>[0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]),
        'image/png',
      );
      expect(
        imageMimeForBytes(<int>[0x52, 0x49, 0x46, 0x46, 0, 0, 0, 0, 0x57, 0x45, 0x42, 0x50]),
        'image/webp',
      );
      expect(imageMimeForBytes(const <int>[], fallback: 'image/png'), 'image/png');
    });
  });

  group('Worker form payloads', () {
    test('seat input is deduplicated, bounded and sorted', () {
      expect(parseSeatNumbers('2, 2, 1, 11, x, 4'), [1, 2, 4]);
    });

    test('transport booking carries real ids and seats', () {
      expect(
        transportBookingPayload(scheduleId: ' s-1 ', seats: [2, 3], universityId: ' uni-1 '),
        {'scheduleId': 's-1', 'seats': [2, 3], 'universityId': 'uni-1'},
      );
    });

    test('accommodation, healthcare, jobs and waitlist payloads match the contract', () {
      expect(
        accommodationRequestPayload(listingId: ' l-1 ', message: ' Interested '),
        {'listingId': 'l-1', 'message': 'Interested'},
      );
      expect(
        healthcareAppointmentPayload(
          providerId: 'p-1',
          scheduledAt: DateTime.utc(2026, 2, 3, 9, 30),
          universityId: 'uni-1',
          notes: ' checkup ',
        ),
        {
          'providerId': 'p-1',
          'universityId': 'uni-1',
          'scheduledAt': '2026-02-03T09:30:00.000Z',
          'notes': 'checkup',
        },
      );
      expect(
        jobApplicationPayload(jobId: ' j-1 ', cvUrl: ' https://cv.example/a.pdf ', coverLetter: ' Hi '),
        {'jobId': 'j-1', 'cvUrl': 'https://cv.example/a.pdf', 'coverLetter': 'Hi'},
      );
      expect(
        waitlistPayload(serviceKey: ' kalbi_ai ', email: ' Student@Example.EDU '),
        {'serviceKey': 'kalbi_ai', 'email': 'student@example.edu'},
      );
    });
  });

  group('UniqSnap metadata', () {
    test('viewed and expired snaps are hidden, active snaps are visible', () {
      final now = DateTime(2026, 1, 1, 12);
      final base = {
        'status': 'sent',
        'expiresAt': now.add(const Duration(hours: 1)).toIso8601String(),
      };
      expect(uniqSnapVisible(base, now), isTrue);
      expect(uniqSnapVisible({...base, 'status': 'viewed'}, now), isFalse);
      expect(uniqSnapVisible({...base, 'status': 'deleted'}, now), isFalse);
      expect(uniqSnapVisible({...base, 'expiresAt': now.subtract(const Duration(minutes: 1)).toIso8601String()}, now), isFalse);
    });
  });
}
