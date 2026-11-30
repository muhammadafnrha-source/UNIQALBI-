// UniqSnap story behaviour: front-camera default, window quota, grouping,
// viewed-state hiding, expiry filtering and graceful 409 handling. All tests
// stay offline by overriding the story providers and the API-backed service.
import 'package:camera/camera.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:uniqalbi_api_client/api_client.dart';
import 'package:uniqalbi_shared_models/shared_models.dart';
import 'package:uniqalbi_student_app/features/university/university_providers.dart';
import 'package:uniqalbi_student_app/features/uniqsnap/uniqsnap_camera_screen.dart';
import 'package:uniqalbi_student_app/features/uniqsnap/uniqsnap_inbox_screen.dart';
import 'package:uniqalbi_student_app/services/realtime_providers.dart';
import 'package:uniqalbi_student_app/services/uniqsnap_service.dart';

UniqSnap storySnap({
  required String id,
  String senderId = 'user-2',
  String senderName = 'Maya',
  DateTime? createdAt,
  DateTime? expiresAt,
  bool viewedByMe = false,
  bool isOwn = false,
  String mediaType = 'photo',
}) {
  final now = DateTime.now();
  return UniqSnap(
    id: id,
    senderId: senderId,
    senderDisplayName: senderName,
    mediaType: mediaType,
    status: 'active',
    createdAt: createdAt ?? now,
    expiresAt: expiresAt ?? now.add(const Duration(hours: 1)),
    viewedByMe: viewedByMe,
    isOwn: isOwn,
  );
}

class FakeTimestamp {
  FakeTimestamp(this.value);
  final DateTime value;
  DateTime toDate() => value;
}

class StoryFakeService extends UniqSnapService {
  StoryFakeService({this.openError = false, this.durationSec = 30})
      : super(ApiClient(baseUrl: 'http://test', tokenProvider: () async => null));

  final bool openError;
  final int durationSec;
  final List<String> endedSessions = <String>[];

  @override
  Future<Map<String, dynamic>> windowStatus() async => <String, dynamic>{
        'key': '2026-11-30',
        'label': 'Focus window',
        'windowDate': '2026-11-30',
        'remaining': 2,
        'limit': 3,
      };

  @override
  Future<Map<String, dynamic>> openSnap(String id) async {
    if (openError) throw const UniqSnapAlreadyViewedException();
    return <String, dynamic>{
      'sessionId': 'session-$id',
      'mediaType': 'video',
      'viewUrl': 'https://cdn.example.test/$id.mp4',
      'viewingDurationSec': durationSec,
    };
  }

  @override
  Future<void> viewEnd(String id, String sessionId) async {
    endedSessions.add(sessionId);
  }
}

/// Fake Worker used by the views-stream tests. View state comes from
/// deterministic service reads so a rules/index failure cannot block the tray.
class ViewsFallbackService extends UniqSnapService {
  ViewsFallbackService({this.viewed = const <String>{'s1'}, this.failViews = false})
      : super(ApiClient(baseUrl: 'http://test', tokenProvider: () async => null));

  final Set<String> viewed;
  final bool failViews;
  final List<String> requestedIds = <String>[];

  @override
  Future<List<Map<String, dynamic>>> feed() async => <Map<String, dynamic>>[
        <String, dynamic>{'id': 's1'},
        <String, dynamic>{'id': 's2'},
      ];

  @override
  Future<Set<String>> viewedSnapIds(String viewerId, Iterable<String> snapIds) async {
    requestedIds.addAll(snapIds);
    if (failViews) {
      throw StateError('[cloud_firestore/permission-denied] view docs unavailable');
    }
    return viewed;
  }
}

Widget _app(Widget child, List<Override> overrides) => ProviderScope(
      overrides: overrides,
      child: MaterialApp(home: child),
    );

List<Override> _storyOverrides({
  required List<UniqSnap> snaps,
  Set<String> viewed = const <String>{},
  StoryFakeService? service,
}) =>
    <Override>[
      uniqsnapInboxStreamProvider.overrideWith((ref) => Stream.value(snaps)),
      uniqsnapViewsStreamProvider.overrideWith((ref) => Stream.value(viewed)),
      uniqsnapServiceProvider.overrideWithValue(service ?? StoryFakeService()),
    ];

void main() {
  group('front camera default', () {
    test('prefers the front lens regardless of plugin order', () {
      const back = CameraDescription(
        name: 'back',
        lensDirection: CameraLensDirection.back,
        sensorOrientation: 90,
      );
      const front = CameraDescription(
        name: 'front',
        lensDirection: CameraLensDirection.front,
        sensorOrientation: 270,
      );

      expect(pickDefaultCamera(<CameraDescription>[back, front]), front);
      expect(pickDefaultCamera(<CameraDescription>[front, back]), front);
    });

    test('falls back to the first available camera', () {
      const only = CameraDescription(
        name: 'external',
        lensDirection: CameraLensDirection.external,
        sensorOrientation: 0,
      );
      expect(pickDefaultCamera(<CameraDescription>[only]), only);
      expect(() => pickDefaultCamera(const <CameraDescription>[]), throwsStateError);
    });
  });

  group('story helpers', () {
    test('groups by sender, prioritises unseen groups and ignores expires', () {
      final now = DateTime.now();
      final unseen = storySnap(
        id: 's1',
        senderId: 'user-2',
        senderName: 'Maya',
        createdAt: now.subtract(const Duration(minutes: 3)),
      );
      final viewed = storySnap(
        id: 's2',
        senderId: 'user-3',
        senderName: 'Noah',
        createdAt: now.subtract(const Duration(minutes: 2)),
        viewedByMe: true,
      );
      final expired = storySnap(
        id: 's3',
        senderId: 'user-4',
        senderName: 'Expired',
        expiresAt: now.subtract(const Duration(seconds: 1)),
      );

      final visible = visibleStorySnaps(<UniqSnap>[unseen, viewed, expired], const <String>{});
      final groups = groupSnapsBySender(visible);

      expect(visible, <UniqSnap>[unseen, viewed]);
      expect(groups.map((group) => group.senderDisplayName), <String>['Maya', 'Noah']);
      expect(groups.first.hasUnseen, isTrue);
      expect(groups.last.hasUnseen, isFalse);
      expect(groups.map((group) => group.latest.id), <String>['s1', 's2']);
    });

    test('hidden ids and expired snaps never reach the viewer', () {
      final now = DateTime.now();
      final hidden = storySnap(id: 'hidden');
      final expired = storySnap(
        id: 'expired',
        expiresAt: now.subtract(const Duration(minutes: 1)),
      );
      final live = storySnap(id: 'live');

      expect(
        visibleStorySnaps(<UniqSnap>[hidden, expired, live], const <String>{'hidden'}),
        <UniqSnap>[live],
      );
      expect(live.isExpired, isFalse);
      expect(expired.isExpired, isTrue);
    });

    test('fromJson accepts ISO strings, DateTime and Timestamp-like values', () {
      final iso = storySnap(id: 'iso');
      final decoded = UniqSnap.fromJson(iso.toJson());
      expect(decoded.id, 'iso');
      expect(decoded.recipientId, '');
      expect(decoded.expiresAt, iso.expiresAt);

      final stamp = FakeTimestamp(DateTime.utc(2026, 12, 1, 10));
      final fromStamp = UniqSnap.fromJson(<String, dynamic>{
        'id': 'stamp',
        'senderId': 'user-9',
        'expiresAt': stamp,
        'createdAt': DateTime.utc(2026, 11, 30, 9),
      });
      expect(fromStamp.expiresAt, stamp.value);
      expect(fromStamp.createdAt, DateTime.utc(2026, 11, 30, 9));
    });
  });

  testWidgets('window quota and viewed ring render without Firebase', (tester) async {
    final service = StoryFakeService();
    await tester.pumpWidget(_app(
      const UniqSnapInboxScreen(),
      _storyOverrides(
        snaps: <UniqSnap>[
          storySnap(id: 's1', senderId: 'user-2', senderName: 'Maya'),
          storySnap(
            id: 's2',
            senderId: 'user-3',
            senderName: 'Noah',
            viewedByMe: true,
          ),
        ],
        viewed: const <String>{'s2'},
        service: service,
      ),
    ));
    await tester.pumpAndSettle();

    expect(find.textContaining('Focus window · 2 snaps left'), findsOneWidget);
    expect(find.text('Maya'), findsOneWidget);
    expect(find.text('New story · 1 snap'), findsOneWidget);
    expect(find.text('Noah'), findsOneWidget);
    expect(find.text('Viewed · 1 snap'), findsOneWidget);

    await tester.tap(find.text('Maya'));
    await tester.pump();
    await tester.pump();
    expect(
      find.text('Video story preview is unavailable on this device.'),
      findsOneWidget,
    );
    expect(find.byTooltip('Report'), findsOneWidget);
    expect(find.byTooltip('Close'), findsOneWidget);

    await tester.tap(find.byTooltip('Close'));
    await tester.pumpAndSettle();
    expect(service.endedSessions, <String>['session-s1']);
    // Viewed snaps leave the unseen set and cannot be replayed.
    expect(find.text('Maya'), findsNothing);
  });

  testWidgets('a 409 open hides the snap and shows a friendly message', (tester) async {
    await tester.pumpWidget(_app(
      const UniqSnapInboxScreen(),
      _storyOverrides(
        snaps: <UniqSnap>[storySnap(id: 's1', senderId: 'user-2', senderName: 'Maya')],
        service: StoryFakeService(openError: true),
      ),
    ));
    await tester.pumpAndSettle();
    expect(find.text('Maya'), findsOneWidget);

    await tester.tap(find.text('Maya'));
    await tester.pump();
    await tester.pump();
    expect(find.text('You already viewed this snap.'), findsOneWidget);

    await tester.pumpAndSettle();
    expect(find.text('Maya'), findsNothing);
  });

  group('views stream fallback', () {
    ProviderContainer containerFor(ViewsFallbackService service) => ProviderContainer(
          overrides: <Override>[
            authUidProvider.overrideWith((ref) => Stream.value('student-1')),
            uniqsnapServiceProvider.overrideWithValue(service),
            uniqsnapInboxStreamProvider.overrideWith(
              (ref) => Stream.value(const <UniqSnap>[]),
            ),
          ],
        );

    Future<Set<String>> readViews(ProviderContainer container) async {
      // StreamProvider state is populated on the next microtask. Prime auth and
      // subscribe before awaiting the first value so the test is deterministic
      // even after earlier widget tests have run in the same isolate.
      container.read(authUidProvider);
      await Future<void>.delayed(Duration.zero);
      final subscription = container.listen(uniqsnapViewsStreamProvider, (_, __) {});
      try {
        return await container.read(uniqsnapViewsStreamProvider.future);
      } finally {
        subscription.close();
      }
    }

    test('uses deterministic view ids from the service', () async {
      final service = ViewsFallbackService();
      final container = containerFor(service);
      addTearDown(container.dispose);

      final ids = await readViews(container);
      expect(ids, <String>{'s1'});
      expect(service.requestedIds, contains('s1'));
      expect(container.read(uniqsnapViewsStreamProvider).hasError, isFalse);
    });

    test('swallows Firestore permission errors and yields an empty set', () async {
      final container = containerFor(ViewsFallbackService(failViews: true));
      addTearDown(container.dispose);
      final ids = await readViews(container);
      expect(ids, isEmpty);
      expect(container.read(uniqsnapViewsStreamProvider).hasError, isFalse);
    });
  });

  testWidgets('expired snaps are excluded from the tray', (tester) async {
    await tester.pumpWidget(_app(
      const UniqSnapInboxScreen(),
      _storyOverrides(
        snaps: <UniqSnap>[
          storySnap(
            id: 'expired',
            senderName: 'Expired Sender',
            expiresAt: DateTime.now().subtract(const Duration(minutes: 1)),
          ),
        ],
      ),
    ));
    await tester.pumpAndSettle();

    expect(find.text('No snaps yet'), findsOneWidget);
    expect(find.text('Expired Sender'), findsNothing);
  });

  testWidgets('a stale Firestore permission error does not block the tray', (tester) async {
    await tester.pumpWidget(_app(
      const UniqSnapInboxScreen(),
      <Override>[
        uniqsnapInboxStreamProvider.overrideWith(
          (ref) => Stream<List<UniqSnap>>.error(
            StateError('[cloud_firestore/permission-denied] Missing or insufficient permissions'),
          ),
        ),
        uniqsnapViewsStreamProvider.overrideWith((ref) => Stream.value(const <String>{})),
        uniqsnapServiceProvider.overrideWithValue(StoryFakeService()),
      ],
    ));
    await tester.pumpAndSettle();

    expect(find.textContaining('Could not load stories'), findsNothing);
    expect(find.text('No snaps yet'), findsOneWidget);
  });

  testWidgets('a genuine Worker failure surfaces an error with retry', (tester) async {
    await tester.pumpWidget(_app(
      const UniqSnapInboxScreen(),
      <Override>[
        uniqsnapInboxStreamProvider.overrideWith(
          (ref) => Stream<List<UniqSnap>>.error(StateError('Worker offline')),
        ),
        uniqsnapViewsStreamProvider.overrideWith((ref) => Stream.value(const <String>{})),
        uniqsnapServiceProvider.overrideWithValue(StoryFakeService()),
      ],
    ));
    await tester.pumpAndSettle();

    expect(
      find.textContaining('Could not load stories: Bad state: Worker offline'),
      findsOneWidget,
    );
  });
}
