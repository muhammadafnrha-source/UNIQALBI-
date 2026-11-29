import 'banner.dart';

class ProviderProfile {
  final String uid;
  final String email;
  final String displayName;
  final String? phone;
  final String universityId;
  final List<String> serviceCategoryKeys;
  final String status;
  final bool approved;
  final DateTime? createdAt;
  final DateTime? updatedAt;

  const ProviderProfile({
    required this.uid,
    required this.email,
    required this.displayName,
    this.phone,
    required this.universityId,
    this.serviceCategoryKeys = const <String>[],
    this.status = 'pending',
    this.approved = false,
    this.createdAt,
    this.updatedAt,
  });

  bool get canSignIn => status == 'active' && approved;

  factory ProviderProfile.fromJson(Map<String, dynamic> json) => ProviderProfile(
        uid: (json['uid'] ?? json['id'] ?? '') as String,
        email: (json['email'] ?? '') as String,
        displayName: (json['displayName'] ?? '') as String,
        phone: json['phone'] as String?,
        universityId: (json['universityId'] ?? '') as String,
        serviceCategoryKeys:
            (json['serviceCategoryKeys'] as List<dynamic>? ?? const <dynamic>[])
                .whereType<String>()
                .toList(),
        status: (json['status'] ?? 'pending') as String,
        approved: json['approved'] as bool? ?? false,
        createdAt: parseDate(json['createdAt']),
        updatedAt: parseDate(json['updatedAt']),
      );

  Map<String, dynamic> toJson() => {
        'uid': uid,
        'email': email,
        'displayName': displayName,
        'phone': phone,
        'universityId': universityId,
        'serviceCategoryKeys': serviceCategoryKeys,
        'status': status,
        'approved': approved,
      };
}
