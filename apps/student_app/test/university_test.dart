import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:uniqalbi_shared_models/shared_models.dart';
import 'package:uniqalbi_student_app/features/university/university_providers.dart';
import 'package:uniqalbi_student_app/features/university/university_selection_screen.dart';

void main() {
  test('universityFromData uses document id and tolerates legacy documents', () {
    final university = universityFromData('doc-1', {
      'name': 'New University',
      'emailDomains': ['student.example.edu'],
    });
    expect(university.id, 'doc-1');
    expect(university.name, 'New University');
    expect(university.status, 'active');
    expect(university.emailDomains, ['student.example.edu']);

    final legacy = universityFromData('legacy', {'id': 'explicit-id', 'name': 'Legacy'});
    expect(legacy.id, 'explicit-id');
    expect(legacy.slug, '');
    expect(legacy.emailDomains, isEmpty);
  });

  testWidgets('selection screen renders universities from the live provider', (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          universitiesStreamProvider.overrideWith(
            (ref) => Stream.value([
              const University(id: 'u1', name: 'Admin Added University', slug: 'admin-added'),
            ]),
          ),
          authUidProvider.overrideWith((ref) => Stream.value('student-1')),
          currentUserDocProvider.overrideWith((ref) => Stream.value(null)),
        ],
        child: const MaterialApp(home: UniversitySelectionScreen()),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Admin Added University'), findsOneWidget);
  });
}
