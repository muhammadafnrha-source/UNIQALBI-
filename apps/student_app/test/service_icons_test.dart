import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:uniqalbi_shared_models/shared_models.dart';
import 'package:uniqalbi_student_app/features/services/service_icons.dart';
import 'package:uniqalbi_student_app/features/services/services_screen.dart';
import 'package:uniqalbi_student_app/services/realtime_providers.dart';

void main() {
  test('service icons fall back visibly for null/empty/unknown values', () {
    expect(serviceIconForValue(null), fallbackServiceIcon);
    expect(serviceIconForValue(''), fallbackServiceIcon);
    expect(serviceIconForValue('definitely-not-an-icon'), fallbackServiceIcon);
    expect(serviceIconForCategory(icon: null, key: 'food'), Icons.restaurant_rounded);
    expect(serviceIconForCategory(icon: 'restaurant', key: 'food'), Icons.restaurant_rounded);
  });

  testWidgets('ServicesScreen paints a visible icon for unknown/null icon fields',
      (tester) async {
    await tester.pumpWidget(ProviderScope(
      overrides: [
        serviceCategoriesStreamProvider.overrideWith(
          (ref) => Stream.value([
            const ServiceCategory(
              id: 'c-unknown',
              key: 'mystery_service',
              name: 'Mystery',
              icon: null,
            ),
            const ServiceCategory(
              id: 'c-food',
              key: 'food',
              name: 'Food',
              icon: 'restaurant',
            ),
          ]),
        ),
      ],
      child: const MaterialApp(home: ServicesScreen()),
    ));
    await tester.pumpAndSettle();

    expect(find.text('Mystery'), findsOneWidget);
    expect(find.text('Food'), findsWidgets);
    expect(find.byIcon(fallbackServiceIcon), findsWidgets);
    expect(find.byIcon(Icons.restaurant_rounded), findsWidgets);
  });
}
