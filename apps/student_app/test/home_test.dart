// apps/student_app/test/home_test.dart
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uniqalbi_student_app/data/local/cache_providers.dart';
import 'package:uniqalbi_student_app/features/university/university_providers.dart';
import 'test_helpers.dart';
import 'package:uniqalbi_student_app/features/home/home_screen.dart';

void main() {
  testWidgets('HomeScreen renders', (tester) async {
    await tester.pumpWidget(ProviderScope(
      overrides: [
        offlineCacheProvider.overrideWithValue(emptyOfflineCache()),
        selectedUniversityProvider.overrideWithValue(const AsyncValue.data(null)),
      ],
      child: const MaterialApp(home: HomeScreen()),
    ));
    await tester.pumpAndSettle();
    expect(find.text('Good morning, Student'), findsOneWidget);
    expect(find.text('Services'), findsAtLeastNWidgets(1));
  });
}
