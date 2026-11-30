import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uniqalbi_api_client/api_client.dart';
import 'package:uniqalbi_shared_models/shared_models.dart';
import 'package:uniqalbi_student_app/data/local/cache_providers.dart';
import 'package:uniqalbi_student_app/services/uniqsnap_service.dart';
import 'test_helpers.dart';
import 'package:uniqalbi_student_app/features/transport/transport_screen.dart';
import 'package:uniqalbi_student_app/features/accommodation/accommodation_screen.dart';
import 'package:uniqalbi_student_app/features/healthcare/healthcare_screen.dart';
import 'package:uniqalbi_student_app/features/jobs/jobs_screen.dart';
import 'package:uniqalbi_student_app/features/community/community_feed_screen.dart';
import 'package:uniqalbi_student_app/features/services/services_screen.dart';
import 'package:uniqalbi_student_app/features/notifications/notifications_screen.dart';
import 'package:uniqalbi_student_app/features/coming_soon/coming_soon_screen.dart';
import 'package:uniqalbi_student_app/features/uniqsnap/uniqsnap_inbox_screen.dart';
import 'package:uniqalbi_student_app/features/university/university_providers.dart';
import 'package:uniqalbi_student_app/services/coming_soon_service.dart';
import 'package:uniqalbi_student_app/services/notification_repository.dart';
import 'package:uniqalbi_student_app/services/realtime_providers.dart';

// All realtime providers are overridden with fixed streams so widget tests
// never touch Firebase. The in-memory store keeps tests free of real SQLite.
List<Override> get _commonOverrides => [
      offlineCacheProvider.overrideWithValue(emptyOfflineCache()),
      authUidProvider.overrideWith((ref) => Stream.value(null)),
      currentUserDocProvider.overrideWith((ref) => Stream.value(null)),
    ];

Widget _app(Widget home, [List<Override> overrides = const []]) => ProviderScope(
      overrides: [..._commonOverrides, ...overrides],
      child: MaterialApp(home: home),
    );

void main() {
  testWidgets('TransportScreen renders', (tester) async {
    await tester.pumpWidget(_app(const TransportScreen()));
    await tester.pumpAndSettle();
    expect(find.text('Transportation'), findsOneWidget);
    expect(find.text('No trips available'), findsOneWidget);
  });

  testWidgets('AccommodationScreen renders', (tester) async {
    await tester.pumpWidget(_app(const AccommodationScreen()));
    await tester.pumpAndSettle();
    expect(find.text('Accommodation'), findsWidgets);
    expect(find.text('No listings yet'), findsOneWidget);
  });

  testWidgets('HealthcareScreen renders', (tester) async {
    await tester.pumpWidget(_app(const HealthcareScreen()));
    await tester.pumpAndSettle();
    expect(find.text('Healthcare'), findsWidgets);
    expect(find.text('No providers yet'), findsOneWidget);
  });

  testWidgets('JobsScreen renders', (tester) async {
    await tester.pumpWidget(_app(const JobsScreen()));
    await tester.pumpAndSettle();
    expect(find.text('Jobs & Opportunities'), findsOneWidget);
    expect(find.text('No jobs yet'), findsOneWidget);
  });

  testWidgets('CommunityFeedScreen is university-scoped', (tester) async {
    await tester.pumpWidget(_app(const CommunityFeedScreen()));
    await tester.pumpAndSettle();
    expect(find.text('Community'), findsWidgets);
    expect(find.text('Select your university'), findsOneWidget);
  });

  testWidgets('ServicesScreen renders live categories', (tester) async {
    await tester.pumpWidget(_app(
      const ServicesScreen(),
      [
        serviceCategoriesStreamProvider.overrideWith(
          (ref) => Stream.value([
            const ServiceCategory(id: 'c-1', key: 'food', name: 'Food'),
          ]),
        ),
      ],
    ));
    await tester.pumpAndSettle();
    expect(find.text('Services'), findsOneWidget);
    expect(find.text('Food'), findsWidgets);
  });

  testWidgets('Notification inbox renders realtime and broadcast items', (tester) async {
    await tester.pumpWidget(_app(
      const NotificationsScreen(),
      [
        ownNotificationsStreamProvider.overrideWith((ref) => Stream.value(const [])),
        broadcastNotificationsProvider.overrideWith((ref) => Future.value(const [])),
      ],
    ));
    await tester.pumpAndSettle();
    expect(find.text('Notifications'), findsOneWidget);
    expect(find.text('No notifications yet'), findsOneWidget);
  });

  testWidgets('ComingSoonScreen renders Worker content', (tester) async {
    await tester.pumpWidget(_app(
      const ComingSoonScreen(serviceKey: 'kalbi_ai'),
      [
        comingSoonPageProvider.overrideWith((ref, key) => Future.value({
              'key': key,
              'title': 'Kalbi AI',
              'description': 'Your study assistant',
              'enabled': true,
            })),
      ],
    ));
    await tester.pumpAndSettle();
    expect(find.text('Kalbi AI'), findsWidgets);
    expect(find.text('Your study assistant'), findsOneWidget);
    expect(find.text('Notify Me'), findsOneWidget);
  });

  testWidgets('UniqSnap stories render the university tray and window quota', (tester) async {
    await tester.pumpWidget(_app(
      const UniqSnapInboxScreen(),
      [
        uniqsnapInboxStreamProvider.overrideWith((ref) => Stream.value(const [])),
        uniqsnapViewsStreamProvider.overrideWith((ref) => Stream.value(const <String>{})),
        uniqsnapServiceProvider.overrideWithValue(FakeUniqSnapService()),
      ],
    ));
    await tester.pumpAndSettle();
    expect(find.text('UniqSnap Stories'), findsOneWidget);
    expect(find.text('No snaps yet'), findsOneWidget);
    expect(find.textContaining('Study day'), findsWidgets);
    expect(find.textContaining('2 snaps left'), findsOneWidget);
  });

  testWidgets('UniqSnap tray excludes expired university snaps', (tester) async {
    final now = DateTime.now();
    await tester.pumpWidget(_app(
      const UniqSnapInboxScreen(),
      [
        uniqsnapInboxStreamProvider.overrideWith(
          (ref) => Stream.value(<UniqSnap>[
            UniqSnap(
              id: 'expired',
              senderId: 'student-2',
              senderDisplayName: 'Expired Sender',
              mediaType: 'photo',
              status: 'active',
              createdAt: now,
              expiresAt: now.subtract(const Duration(minutes: 1)),
            ),
            UniqSnap(
              id: 'live',
              senderId: 'student-3',
              senderDisplayName: 'Live Sender',
              mediaType: 'photo',
              status: 'active',
              createdAt: now,
              expiresAt: now.add(const Duration(minutes: 30)),
            ),
          ]),
        ),
        uniqsnapViewsStreamProvider.overrideWith((ref) => Stream.value(const <String>{})),
        uniqsnapServiceProvider.overrideWithValue(FakeUniqSnapService()),
      ],
    ));
    await tester.pumpAndSettle();

    expect(find.text('Live Sender'), findsOneWidget);
    expect(find.text('Expired Sender'), findsNothing);
  });
}

class FakeUniqSnapService extends UniqSnapService {
  FakeUniqSnapService()
      : super(ApiClient(baseUrl: 'http://test', tokenProvider: () async => null));

  @override
  Future<Map<String, dynamic>> windowStatus() async => <String, dynamic>{
        'key': '2026-11-30',
        'label': 'Study day window',
        'remaining': 2,
        'limit': 3,
      };
}
