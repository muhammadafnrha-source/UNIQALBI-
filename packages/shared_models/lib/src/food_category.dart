class FoodCategory {
  final String id;
  final String key;
  final String name;
  final int order;
  final String status;

  const FoodCategory({
    required this.id,
    required this.key,
    required this.name,
    this.order = 0,
    this.status = 'active',
  });

  factory FoodCategory.fromJson(Map<String, dynamic> json) => FoodCategory(
        id: (json['id'] ?? json['documentId'] ?? '') as String,
        key: (json['key'] ?? json['id'] ?? '') as String,
        name: (json['name'] ?? '') as String,
        order: (json['order'] as num?)?.toInt() ?? 0,
        status: (json['status'] ?? 'active') as String,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'key': key,
        'name': name,
        'order': order,
        'status': status,
      };
}
