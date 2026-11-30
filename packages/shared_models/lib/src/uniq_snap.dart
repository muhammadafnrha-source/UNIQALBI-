// lib/src/uniq_snap.dart
//
// University-scoped story metadata. `recipientId` is kept only so older
// payloads and cached Firestore documents can still be decoded.
class UniqSnap {
  final String id;
  final String senderId;
  final String recipientId;
  final String mediaType;
  final String status;
  final DateTime expiresAt;
  final DateTime createdAt;

  final String universityId;
  final String senderDisplayName;
  final String? senderPhotoUrl;
  final String windowKey;
  final DateTime? windowDate;
  final bool viewedByMe;
  final bool isOwn;
  final String deletionStatus;

  const UniqSnap({
    required this.id,
    required this.senderId,
    this.recipientId = '',
    required this.mediaType,
    required this.status,
    required this.expiresAt,
    required this.createdAt,
    this.universityId = '',
    this.senderDisplayName = '',
    this.senderPhotoUrl,
    this.windowKey = '',
    this.windowDate,
    this.viewedByMe = false,
    this.isOwn = false,
    this.deletionStatus = '',
  });

  /// A snap is hidden as soon as its expiry instant passes. Using `isAfter`
  /// means a snap expiring exactly "now" is already gone.
  bool get isExpired => !expiresAt.isAfter(DateTime.now());

  String get displaySenderName {
    final name = senderDisplayName.trim();
    if (name.isNotEmpty) return name;
    if (senderId.isEmpty) return 'A classmate';
    if (senderId.length <= 8) return senderId;
    return '${senderId.substring(0, 8)}…';
  }

  UniqSnap copyWith({
    String? id,
    String? senderId,
    String? recipientId,
    String? mediaType,
    String? status,
    DateTime? expiresAt,
    DateTime? createdAt,
    String? universityId,
    String? senderDisplayName,
    Object? senderPhotoUrl = _sentinel,
    String? windowKey,
    Object? windowDate = _sentinel,
    bool? viewedByMe,
    bool? isOwn,
    String? deletionStatus,
  }) {
    return UniqSnap(
      id: id ?? this.id,
      senderId: senderId ?? this.senderId,
      recipientId: recipientId ?? this.recipientId,
      mediaType: mediaType ?? this.mediaType,
      status: status ?? this.status,
      expiresAt: expiresAt ?? this.expiresAt,
      createdAt: createdAt ?? this.createdAt,
      universityId: universityId ?? this.universityId,
      senderDisplayName: senderDisplayName ?? this.senderDisplayName,
      senderPhotoUrl: identical(senderPhotoUrl, _sentinel)
          ? this.senderPhotoUrl
          : senderPhotoUrl as String?,
      windowKey: windowKey ?? this.windowKey,
      windowDate: identical(windowDate, _sentinel) ? this.windowDate : windowDate as DateTime?,
      viewedByMe: viewedByMe ?? this.viewedByMe,
      isOwn: isOwn ?? this.isOwn,
      deletionStatus: deletionStatus ?? this.deletionStatus,
    );
  }

  factory UniqSnap.fromJson(Map<String, dynamic> json) {
    final now = DateTime.now();
    return UniqSnap(
      id: _string(json['id']),
      senderId: _string(json['senderId']),
      recipientId: _string(json['recipientId']),
      mediaType: _string(json['mediaType'], fallback: 'photo'),
      status: _string(json['status'], fallback: 'active'),
      expiresAt: _date(json['expiresAt']) ?? now.add(const Duration(hours: 24)),
      createdAt: _date(json['createdAt']) ?? now,
      universityId: _string(json['universityId']),
      senderDisplayName: _string(json['senderDisplayName']),
      senderPhotoUrl: _nullableString(json['senderPhotoUrl']),
      windowKey: _string(json['windowKey']),
      windowDate: _date(json['windowDate']),
      viewedByMe: json['viewedByMe'] == true ||
          '${json['viewedByMe'] ?? ''}'.toLowerCase() == 'true',
      isOwn: json['isOwn'] == true || '${json['isOwn'] ?? ''}'.toLowerCase() == 'true',
      deletionStatus: _string(json['deletionStatus']),
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
        'id': id,
        'senderId': senderId,
        'recipientId': recipientId,
        'mediaType': mediaType,
        'status': status,
        'expiresAt': expiresAt.toIso8601String(),
        'createdAt': createdAt.toIso8601String(),
        'universityId': universityId,
        'senderDisplayName': senderDisplayName,
        if (senderPhotoUrl != null) 'senderPhotoUrl': senderPhotoUrl,
        'windowKey': windowKey,
        if (windowDate != null) 'windowDate': windowDate!.toIso8601String(),
        'viewedByMe': viewedByMe,
        'isOwn': isOwn,
        'deletionStatus': deletionStatus,
      };
}

// Marks "leave unchanged" for nullable fields in copyWith.
const Object _sentinel = Object();

String _string(Object? value, {String fallback = ''}) {
  if (value is String && value.isNotEmpty) return value;
  return fallback;
}

String? _nullableString(Object? value) {
  if (value is String && value.isNotEmpty) return value;
  return null;
}

/// Worker payloads carry ISO strings; Firestore snapshots carry `Timestamp`s;
/// a few admin clients send milliseconds since epoch. All three are accepted.
DateTime? _date(Object? value) {
  if (value == null) return null;
  if (value is DateTime) return value;
  if (value is String) return DateTime.tryParse(value);
  if (value is num) return DateTime.fromMillisecondsSinceEpoch(value.toInt());
  try {
    final dynamic dynamicValue = value;
    final dynamic converted =
        dynamicValue.toDate?.call() ?? dynamicValue.toDateTime?.call();
    if (converted is DateTime) return converted;
    if (converted is String) return DateTime.tryParse(converted);
    if (converted is num) {
      return DateTime.fromMillisecondsSinceEpoch(converted.toInt());
    }
  } catch (_) {
    return null;
  }
  return null;
}
