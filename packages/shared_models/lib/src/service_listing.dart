import 'banner.dart';

class ServiceListing {
  final String id;
  final String serviceKey;
  final String providerId;
  final String vendorId;
  final String universityId;
  final String categoryId;
  final String title;
  final String description;
  final String imageUrl;
  final int priceMinor;
  final String currency;
  final bool available;
  final String approvalStatus;
  final String status;
  final DateTime? createdAt;
  final DateTime? updatedAt;

  const ServiceListing({
    required this.id,
    required this.serviceKey,
    required this.providerId,
    this.vendorId = '',
    required this.universityId,
    this.categoryId = '',
    required this.title,
    this.description = '',
    this.imageUrl = '',
    this.priceMinor = 0,
    this.currency = 'LKR',
    this.available = true,
    this.approvalStatus = 'pending',
    this.status = 'active',
    this.createdAt,
    this.updatedAt,
  });

  String get name => title;

  bool get isApprovedAndAvailable =>
      approvalStatus == 'approved' && available && status == 'active';

  factory ServiceListing.fromJson(Map<String, dynamic> json) => ServiceListing(
        id: (json['id'] ?? json['documentId'] ?? '') as String,
        serviceKey: (json['serviceKey'] ?? '') as String,
        providerId: (json['providerId'] ?? json['vendorId'] ?? '') as String,
        vendorId: (json['vendorId'] ?? json['providerId'] ?? '') as String,
        universityId: (json['universityId'] ?? '') as String,
        categoryId: (json['categoryId'] ?? '') as String,
        title: (json['title'] ?? json['name'] ?? '') as String,
        description: (json['description'] ?? '') as String,
        imageUrl: (json['imageUrl'] ?? '') as String,
        priceMinor: (json['priceMinor'] as num?)?.toInt() ?? 0,
        currency: (json['currency'] ?? 'LKR') as String,
        available: json['available'] as bool? ?? true,
        approvalStatus: (json['approvalStatus'] ?? 'pending') as String,
        status: (json['status'] ?? 'active') as String,
        createdAt: parseDate(json['createdAt']),
        updatedAt: parseDate(json['updatedAt']),
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'serviceKey': serviceKey,
        'providerId': providerId,
        'vendorId': vendorId,
        'universityId': universityId,
        'categoryId': categoryId,
        'title': title,
        'description': description,
        'imageUrl': imageUrl,
        'priceMinor': priceMinor,
        'currency': currency,
        'available': available,
        'approvalStatus': approvalStatus,
        'status': status,
      };
}
