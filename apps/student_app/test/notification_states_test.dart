// Notification inbox resilience: one failed source must not hide the other,
// and the Worker's user-targeted copies must survive the one-shot fetch.
import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:uniqalbi_api_client/api_client.dart';
import 'package:uniqalbi_shared_models/shared_models.dart';
import 'package:uniqalbi_student_app/data/local/cache_providers.dart';
import 'package:uniqalbi_student_app/features/notifications/notifications_screen.dart';
import 'package:uniqalbi_student_app/features/university/university_providers.dart';
import 'package:uniqalbi_student_app/services/notification_repository.dart';
import 'package:uniqalbi_student_app/services/realtime_providers.dart';

import 'test_helpers.dart';

List<Override> get _commonOverrides => [
      offlineCacheProvider.overrideWithValue(emptyOfflineCache()),
      authUidProvider.overrideWith((ref) => Stream.value(null)),
      currentUserDocProvider.overrideWith((ref) => Stream.value(null)),
    ];

Widget _screen(List<Override> overrides) => ProviderScope(
      overrides: [..._commonOverrides, ...overrides],
      child: const MaterialApp(home: NotificationsScreen()),
    );

class _JsonAdapter implements HttpClientAdapter {
  _JsonAdapter(this.payload);

  final Object payload;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    return ResponseBody.fromString(
      jsonEncode(payload),
      200,
      headers: {Headers.contentTypeHeader: [Headers.jsonContentType]},
    );
  }

  @override
  void close({bool force = false}) {}
}

void main() {
  testWidgets('shows a broadcast error while own notifications still render', (tester) async {
    await tester.pumpWidget(_screen([
      ownNotificationsStreamProvider.overrideWith(
        (ref) => Stream.value(const [
          AppNotification(id: 'own-1', title: 'Own update', body: 'From Firestore'),
        ]),
      ),
      broadcastNotificationsProvider.overrideWith(
        (ref) => Future<List<AppNotification>>.error(StateError('worker down'), StackTrace.empty),
      ),
    ]));
    await tester.pumpAndSettle();

    expect(find.textContaining('Could not load broadcasts'), findsOneWidget);
    expect(find.text('Own update'), findsOneWidget);
    expect(find.text('No notifications yet'), findsNothing);
  });

  testWidgets('shows an own-stream error while broadcast notifications still render', (tester) async {
    await tester.pumpWidget(_screen([
      ownNotificationsStreamProvider.overrideWith(
        (ref) => Stream<List<AppNotification>>.error(StateError('firestore down'), StackTrace.empty),
      ),
      broadcastNotificationsProvider.overrideWith(
        (ref) => Future.value(const [
          AppNotification(id: 'broadcast-1', title: 'Broadcast update', body: 'From Worker'),
        ]),
      ),
    ]));
    await tester.pumpAndSettle();

    expect(find.textContaining('Could not load your notifications'), findsOneWidget);
    expect(find.text('Broadcast update'), findsOneWidget);
  });

  testWidgets('shows the empty state when both sources succeed with no notifications', (tester) async {
    await tester.pumpWidget(_screen([
      ownNotificationsStreamProvider.overrideWith((ref) => Stream.value(const <AppNotification>[])),
      broadcastNotificationsProvider.overrideWith((ref) => Future.value(const <AppNotification>[])),
    ]));
    await tester.pumpAndSettle();

    expect(find.text('No notifications yet'), findsOneWidget);
    expect(find.textContaining('Could not load'), findsNothing);
  });

  testWidgets('renders realtime and Worker items once, preferring the realtime copy', (tester) async {
    await tester.pumpWidget(_screen([
      ownNotificationsStreamProvider.overrideWith(
        (ref) => Stream.value(const [
          AppNotification(id: 'n-1', title: 'Own update', body: 'Live copy'),
        ]),
      ),
      broadcastNotificationsProvider.overrideWith(
        (ref) => Future.value(const [
          AppNotification(id: 'n-1', title: 'Stale duplicate', body: 'Old Worker copy'),
          AppNotification(id: 'n-2', title: 'Broadcast update', body: 'Worker only'),
        ]),
      ),
    ]));
    await tester.pumpAndSettle();

    expect(find.text('Own update'), findsOneWidget);
    expect(find.text('Broadcast update'), findsOneWidget);
    expect(find.text('Stale duplicate'), findsNothing);
    expect(find.text('Live copy'), findsOneWidget);
  });

  test('fetchBroadcasts keeps user-targeted Worker docs and dedupes by id', () async {
    final api = ApiClient(baseUrl: 'http://test', tokenProvider: () async => null);
    api.dio.httpClientAdapter = _JsonAdapter({
      'data': [
        {
          'name': 'notifications/u1_legacy-a',
          'fields': {
            'userId': {'stringValue': 'u1'},
            'title': {'stringValue': 'Legacy broadcast'},
            'body': {'stringValue': 'Materialised for the caller'},
            'read': {'booleanValue': false},
            'createdAt': {'timestampValue': '2026-01-01T00:00:00Z'},
          },
        },
        {'id': 'u1_legacy-a', 'userId': 'u1', 'title': 'Duplicate', 'body': 'Same id'},
        {'id': 'targeted-2', 'userId': 'u1', 'title': 'Targeted', 'body': 'Kept too'},
      ],
    });

    final rows = await NotificationsRepository(api).fetchBroadcasts();

    expect(rows.map((n) => n.id), ['u1_legacy-a', 'targeted-2']);
    expect(rows.first.userId, 'u1');
    expect(rows.first.title, 'Legacy broadcast');
    expect(rows.last.title, 'Targeted');
  });
}
