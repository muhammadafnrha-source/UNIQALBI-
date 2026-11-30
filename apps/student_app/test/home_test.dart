// apps/student_app/test/home_test.dart
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:uniqalbi_design_system/design_system.dart';
import 'package:uniqalbi_student_app/data/local/cache_providers.dart';
import 'package:uniqalbi_student_app/features/home/home_screen.dart';
import 'package:uniqalbi_student_app/features/university/university_providers.dart';
import 'package:uniqalbi_student_app/services/realtime_providers.dart';
import 'package:uniqalbi_student_app/utils/app_helpers.dart';

import 'test_helpers.dart';

void main() {
  testWidgets('HomeScreen renders a dynamic greeting and live service tiles', (tester) async {
    await tester.pumpWidget(ProviderScope(
      overrides: [
        offlineCacheProvider.overrideWithValue(emptyOfflineCache()),
        authUidProvider.overrideWith((ref) => Stream.value(null)),
        currentUserDocProvider.overrideWith((ref) => Stream.value(null)),
        selectedUniversityProvider.overrideWithValue(const AsyncValue.data(null)),
        currentDisplayNameProvider.overrideWithValue('Ada Lovelace'),
        ownNotificationsStreamProvider.overrideWith((ref) => Stream.value(const [])),
        activeBannersStreamProvider.overrideWith((ref) => Stream.value(const [])),
        serviceCategoriesStreamProvider.overrideWith((ref) => Stream.value(const [])),
        publishedAnnouncementsStreamProvider.overrideWith((ref) => Stream.value(const [])),
      ],
      // The service-border glow is an intentionally repeating animation;
      // disable tickers so pumpAndSettle can converge in the test.
      child: const MaterialApp(home: TickerMode(enabled: false, child: HomeScreen())),
    ));
    await tester.pumpAndSettle();

    expect(find.text(greetingFor(DateTime.now(), 'Ada Lovelace')), findsOneWidget);
    expect(find.text('Services'), findsWidgets);
    expect(find.text('Highlights'), findsOneWidget);
    expect(find.text('No services available yet'), findsOneWidget);
    expect(find.byType(UniQalbiLogo), findsWidgets);
  });
}
