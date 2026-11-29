// lib/src/food_order.dart
class FoodOrder {
  final String id;
  final String universityId;
  final String studentId;
  final String vendorId;
  final int totalMinor;
  final String currency;
  final String status;
  final String paymentStatus;
  final String paymentMethod;
  final DateTime createdAt;
  const FoodOrder({
    required this.id,
    required this.universityId,
    required this.studentId,
    required this.vendorId,
    required this.totalMinor,
    this.currency = 'LKR',
    required this.status,
    required this.paymentStatus,
    required this.paymentMethod,
    required this.createdAt,
  });

  factory FoodOrder.fromJson(Map<String, dynamic> json) => FoodOrder(
        id: json['id'] as String,
        universityId: json['universityId'] as String,
        studentId: json['studentId'] as String,
        vendorId: json['vendorId'] as String,
        totalMinor: json['totalMinor'] as int,
        currency: json['currency'] as String? ?? 'LKR',
        status: json['status'] as String,
        paymentStatus: json['paymentStatus'] as String,
        paymentMethod: json['paymentMethod'] as String,
        createdAt: DateTime.parse(json['createdAt'] as String),
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'universityId': universityId,
        'studentId': studentId,
        'vendorId': vendorId,
        'totalMinor': totalMinor,
        'currency': currency,
        'status': status,
        'paymentStatus': paymentStatus,
        'paymentMethod': paymentMethod,
        'createdAt': createdAt.toIso8601String(),
      };
}
