// lib/src/uniq_snap.dart
class UniqSnap {
  final String id;
  final String senderId;
  final String recipientId;
  final String mediaType;
  final String status;
  final DateTime expiresAt;
  final DateTime createdAt;
  const UniqSnap({
    required this.id,
    required this.senderId,
    required this.recipientId,
    required this.mediaType,
    required this.status,
    required this.expiresAt,
    required this.createdAt,
  });

  factory UniqSnap.fromJson(Map<String, dynamic> json) => UniqSnap(
        id: json['id'] as String,
        senderId: json['senderId'] as String,
        recipientId: json['recipientId'] as String,
        mediaType: json['mediaType'] as String,
        status: json['status'] as String,
        expiresAt: DateTime.parse(json['expiresAt'] as String),
        createdAt: DateTime.parse(json['createdAt'] as String),
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'senderId': senderId,
        'recipientId': recipientId,
        'mediaType': mediaType,
        'status': status,
        'expiresAt': expiresAt.toIso8601String(),
        'createdAt': createdAt.toIso8601String(),
      };
}
