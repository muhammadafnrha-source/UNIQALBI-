// Malformed/dynamic Worker values must not throw a cast before the screen can
// render its loaded state.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:uniqalbi_student_app/data/local/cache_providers.dart';
import 'package:uniqalbi_student_app/features/coming_soon/coming_soon_screen.dart';
import 'package:uniqalbi_student_app/features/university/university_providers.dart';
import 'package:uniqalbi_student_app/services/coming_soon_service.dart';

import 'test_helpers.dart';

void main() {
  testWidgets('ComingSoonScreen tolerates non-string map values', (tester) async {
    await tester.pumpWidget(ProviderScope(
      overrides: [
        offlineCacheProvider.overrideWithValue(emptyOfflineCache()),
        authUidProvider.overrideWith((ref) => Stream.value(null)),
        currentUserDocProvider.overrideWith((ref) => Stream.value(null)),
        comingSoonPageProvider.overrideWith(
          (ref, key) => Future.value(<String, dynamic>{
            'key': key,
            'title': 42,
            'description': <String, dynamic>{'nested': true},
            'enabled': 'yes',
          }),
        ),
      ],
      child: const MaterialApp(home: ComingSoonScreen(serviceKey: 'kalbi_ai')),
    ));
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(find.text('42'), findsWidgets);
    expect(find.textContaining('nested'), findsOneWidget);
    expect(find.text('Notify Me'), findsOneWidget);
  });
}
