class BannerItem {
  final String id;
  final String title;
  final String subtitle;
  final String imageUrl;
  final String actionRoute;
  final List<String> universityIds;
  final String status;
  final int order;
  final DateTime? createdAt;
  final DateTime? updatedAt;

  const BannerItem({
    required this.id,
    required this.title,
    this.subtitle = '',
    required this.imageUrl,
    this.actionRoute = '',
    this.universityIds = const <String>[],
    this.status = 'active',
    this.order = 0,
    this.createdAt,
    this.updatedAt,
  });

  bool visibleTo(String? universityId) {
    if (status != 'active') return false;
    if (universityIds.isEmpty) return true;
    return universityId != null && universityIds.contains(universityId);
  }

  factory BannerItem.fromJson(Map<String, dynamic> json) => BannerItem(
        id: (json['id'] ?? json['documentId'] ?? '') as String,
        title: (json['title'] ?? '') as String,
        subtitle: (json['subtitle'] ?? '') as String,
        imageUrl: (json['imageUrl'] ?? '') as String,
        actionRoute: (json['actionRoute'] ?? '') as String,
        universityIds: (json['universityIds'] as List<dynamic>? ?? const <dynamic>[])
            .whereType<String>()
            .toList(),
        status: (json['status'] ?? 'active') as String,
        order: (json['order'] as num?)?.toInt() ?? 0,
        createdAt: parseDate(json['createdAt']),
        updatedAt: parseDate(json['updatedAt']),
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'title': title,
        'subtitle': subtitle,
        'imageUrl': imageUrl,
        'actionRoute': actionRoute,
        'universityIds': universityIds,
        'status': status,
        'order': order,
      };
}

DateTime? parseDate(Object? value) {
  if (value == null) return null;
  if (value is DateTime) return value;
  if (value is String) return DateTime.tryParse(value);
  // Firestore Timestamp and other remote clients expose toDate()/toDateTime().
  try {
    final dynamic dynamicValue = value;
    final dynamic converted = dynamicValue.toDate?.call() ?? dynamicValue.toDateTime?.call();
    if (converted is DateTime) return converted;
    if (converted is String) return DateTime.tryParse(converted);
  } catch (_) {
    return null;
  }
  return null;
}
