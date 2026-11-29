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
