import 'banner.dart';

class Announcement {
  final String id;
  final String title;
  final String body;
  final List<String> universityIds;
  final String status;
  final DateTime? publishedAt;
  final DateTime? expiresAt;
  final int priority;
  final DateTime? createdAt;
  final DateTime? updatedAt;

  const Announcement({
    required this.id,
    required this.title,
    required this.body,
    this.universityIds = const <String>[],
    this.status = 'draft',
    this.publishedAt,
    this.expiresAt,
    this.priority = 0,
    this.createdAt,
    this.updatedAt,
  });

  bool visibleTo(String? universityId, [DateTime? now]) {
    if (status != 'published') return false;
    final current = now ?? DateTime.now();
    if (publishedAt != null && publishedAt!.isAfter(current)) return false;
    if (expiresAt != null && expiresAt!.isBefore(current)) return false;
    if (universityIds.isEmpty) return true;
    return universityId != null && universityIds.contains(universityId);
  }

  factory Announcement.fromJson(Map<String, dynamic> json) => Announcement(
        id: (json['id'] ?? json['documentId'] ?? '') as String,
        title: (json['title'] ?? '') as String,
        body: (json['body'] ?? json['message'] ?? '') as String,
        universityIds: (json['universityIds'] as List<dynamic>? ?? const <dynamic>[])
            .whereType<String>()
            .toList(),
        status: (json['status'] ?? 'draft') as String,
        publishedAt: parseDate(json['publishedAt']),
        expiresAt: parseDate(json['expiresAt']),
        priority: (json['priority'] as num?)?.toInt() ?? 0,
        createdAt: parseDate(json['createdAt']),
        updatedAt: parseDate(json['updatedAt']),
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'title': title,
        'body': body,
        'universityIds': universityIds,
        'status': status,
        'publishedAt': publishedAt?.toIso8601String(),
        'expiresAt': expiresAt?.toIso8601String(),
        'priority': priority,
      };
}
