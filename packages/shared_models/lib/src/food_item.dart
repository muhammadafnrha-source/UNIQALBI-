// lib/src/food_item.dart
class FoodItem {
  final String id;
  final String vendorId;
  final String? universityId;
  final String? categoryId;
  final String name;
  final String? description;
  final String? imageUrl;
  final int priceMinor;
  final int? promoPriceMinor;
  final List<String> allergens;
  final String status;
  final int? stock;
  const FoodItem({
    required this.id,
    required this.vendorId,
    this.universityId,
    this.categoryId,
    required this.name,
    this.description,
    this.imageUrl,
    required this.priceMinor,
    this.promoPriceMinor,
    this.allergens = const [],
    this.status = 'active',
    this.stock,
  });

  int get effectivePrice => promoPriceMinor ?? priceMinor;

  factory FoodItem.fromJson(Map<String, dynamic> json) => FoodItem(
        id: json['id'] as String,
        vendorId: json['vendorId'] as String,
        universityId: json['universityId'] as String?,
        categoryId: json['categoryId'] as String?,
        name: json['name'] as String,
        description: json['description'] as String?,
        imageUrl: json['imageUrl'] as String?,
        priceMinor: json['priceMinor'] as int,
        promoPriceMinor: json['promoPriceMinor'] as int?,
        allergens: (json['allergens'] as List?)?.cast<String>() ?? const [],
        status: json['status'] as String? ?? 'active',
        stock: json['stock'] as int?,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'vendorId': vendorId,
        'universityId': universityId,
        'categoryId': categoryId,
        'name': name,
        'description': description,
        'imageUrl': imageUrl,
        'priceMinor': priceMinor,
        'promoPriceMinor': promoPriceMinor,
        'allergens': allergens,
        'status': status,
        'stock': stock,
      };
}
