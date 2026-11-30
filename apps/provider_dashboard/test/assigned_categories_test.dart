import 'package:flutter_test/flutter_test.dart';
import 'package:uniqalbi_provider_dashboard/domain/provider_policy.dart';

void main() {
  const catalog = [
    <String, dynamic>{'id': 'cat-food', 'key': 'food', 'name': 'Food', 'status': 'active', 'order': 1},
    <String, dynamic>{'id': 'cat-housing', 'key': 'housing', 'name': 'Student Housing', 'status': 'active', 'order': 2},
    <String, dynamic>{'id': 'cat-jobs', 'key': 'jobs', 'name': 'Campus Jobs', 'status': 'active', 'order': 3},
    <String, dynamic>{'id': 'cat-old', 'key': 'transport', 'name': 'Transport', 'status': 'inactive'},
  ];

  test('tabs are derived from assigned keys with live catalog names', () {
    final categories = resolveAssignedCategories(['jobs', 'food'], catalog);
    expect(categories.map((c) => c.name), ['Campus Jobs', 'Food']);
    expect(categories.map((c) => c.key), ['jobs', 'food']);
  });

  test('housing alias is canonicalised and duplicates removed', () {
    final categories = resolveAssignedCategories(['housing', 'accommodation', 'housing'], catalog);
    expect(categories, hasLength(1));
    expect(categories.single.key, 'accommodation');
    expect(categories.single.name, 'Student Housing');
  });

  test('inactive catalog entries are not shown as tabs', () {
    final categories = resolveAssignedCategories(['transport'], catalog);
    expect(categories, isEmpty);
  });

  test('unknown keys use a humanized label rather than a raw ID', () {
    final categories = resolveAssignedCategories(['drone_delivery'], const []);
    expect(categories.single.name, 'Drone Delivery');
    expect(categories.single.key, 'drone_delivery');
  });

  test('no categories are produced without assignments', () {
    expect(resolveAssignedCategories([], catalog), isEmpty);
  });

  test('assigned document ids resolve without falling back to all services', () {
    final categories = resolveAssignedCategories(
      const <String>[],
      catalog,
      assignedCategoryIds: const <String>['cat-food'],
    );
    expect(categories, hasLength(1));
    expect(categories.single.key, 'food');
    expect(categories.single.id, 'cat-food');
    expect(categories.single.name, 'Food');
  });
}
