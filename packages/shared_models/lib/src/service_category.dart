// lib/src/service_category.dart
class ServiceCategory {
  final String id;
  final String key;
  final String name;
  final String? description;
  final String? icon;
  final String status;
  final int order;
  const ServiceCategory({
    required this.id,
    required this.key,
    required this.name,
    this.description,
    this.icon,
    this.status = 'active',
    this.order = 0,
  });

  factory ServiceCategory.fromJson(Map<String, dynamic> json) => ServiceCategory(
        id: json['id'] as String,
        key: json['key'] as String,
        name: json['name'] as String,
        description: json['description'] as String?,
        icon: json['icon'] as String?,
        status: json['status'] as String? ?? 'active',
        order: json['order'] as int? ?? 0,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'key': key,
        'name': name,
        'description': description,
        'icon': icon,
        'status': status,
        'order': order,
      };
}
