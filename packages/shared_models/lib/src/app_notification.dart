import 'banner.dart';

class AppNotification {
  final String id;
  final String userId;
  final String title;
  final String body;
  final String type;
  final String route;
  final String targetId;
  final bool read;
  final DateTime? createdAt;

  const AppNotification({
    required this.id,
    this.userId = '',
    required this.title,
    required this.body,
    this.type = 'system',
    this.route = '',
    this.targetId = '',
    this.read = false,
    this.createdAt,
  });

  factory AppNotification.fromJson(Map<String, dynamic> json) => AppNotification(
        id: (json['id'] ?? json['documentId'] ?? '') as String,
        userId: (json['userId'] ?? '') as String,
        title: (json['title'] ?? '') as String,
        body: (json['body'] ?? '') as String,
        type: (json['type'] ?? 'system') as String,
        route: (json['route'] ?? '') as String,
        targetId: (json['targetId'] ?? '') as String,
        read: json['read'] as bool? ?? false,
        createdAt: parseDate(json['createdAt']),
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'userId': userId,
        'title': title,
        'body': body,
        'type': type,
        'route': route,
        'targetId': targetId,
        'read': read,
      };
}
