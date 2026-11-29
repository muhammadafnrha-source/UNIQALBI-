import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uniqalbi_student_app/data/local/cache_providers.dart';
import 'test_helpers.dart';
import 'package:uniqalbi_student_app/features/transport/transport_screen.dart';
import 'package:uniqalbi_student_app/features/accommodation/accommodation_screen.dart';
import 'package:uniqalbi_student_app/features/healthcare/healthcare_screen.dart';
import 'package:uniqalbi_student_app/features/jobs/jobs_screen.dart';
import 'package:uniqalbi_student_app/features/community/community_feed_screen.dart';

// Screens render their static shell immediately; network-backed lists load
// asynchronously, so pump a frame instead of waiting for all frames to settle.
// The in-memory store keeps widget tests free of real SQLite instances.
Widget _app(Widget home) => ProviderScope(
      overrides: [offlineCacheProvider.overrideWithValue(emptyOfflineCache())],
      child: MaterialApp(home: home),
    );

void main() {
  testWidgets('TransportScreen renders', (tester) async {
    await tester.pumpWidget(_app(const TransportScreen()));
    await tester.pumpAndSettle();
    expect(find.text('Transportation'), findsOneWidget);
  });
  testWidgets('AccommodationScreen renders', (tester) async {
    await tester.pumpWidget(_app(const AccommodationScreen()));
    await tester.pumpAndSettle();
    expect(find.text('Accommodation'), findsOneWidget);
  });
  testWidgets('HealthcareScreen renders', (tester) async {
    await tester.pumpWidget(_app(const HealthcareScreen()));
    await tester.pumpAndSettle();
    expect(find.text('Healthcare'), findsOneWidget);
  });
  testWidgets('JobsScreen renders', (tester) async {
    await tester.pumpWidget(_app(const JobsScreen()));
    await tester.pumpAndSettle();
    expect(find.text('Jobs & Opportunities'), findsOneWidget);
  });
  testWidgets('CommunityFeedScreen renders', (tester) async {
    await tester.pumpWidget(_app(const CommunityFeedScreen()));
    await tester.pumpAndSettle();
    expect(find.text('Community'), findsOneWidget);
  });
}
