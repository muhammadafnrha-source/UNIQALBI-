import 'banner.dart';

/// Parses a Firestore array or a user-friendly comma separated string into a
/// list of non-empty labels. Used for ingredients, allergens and meal schedules.
List<String> parseCsvStrings(dynamic value) {
  if (value is List) {
    return value
        .map((item) => '$item'.trim())
        .where((item) => item.isNotEmpty)
        .toList();
  }
  final text = value is String ? value : '';
  return text
      .split(',')
      .map((item) => item.trim())
      .where((item) => item.isNotEmpty)
      .toList();
}

String joinCsvStrings(Iterable<String> values) => values.join(', ');

/// Parses "Name:120.50" pairs (comma separated) or Firestore maps into the
/// `{name, priceMinor}` shape accepted by the Worker for variations/addons.
List<Map<String, dynamic>> parseNamePriceOptions(dynamic value) {
  final rows = <Map<String, dynamic>>[];
  if (value is List) {
    for (final item in value) {
      if (item is Map) {
        final name = '${item['name'] ?? item['label'] ?? ''}'.trim();
        if (name.isEmpty) continue;
        final minor = (item['priceMinor'] as num?)?.toInt() ??
            _minorFromMajor('${item['price'] ?? '0'}');
        rows.add(<String, dynamic>{'name': name, 'priceMinor': minor});
      } else {
        rows.addAll(_parseOptionLine('$item'));
      }
    }
    return rows;
  }
  final text = value is String ? value : '';
  for (final line in text.split(RegExp(r'[\n,]'))) {
    rows.addAll(_parseOptionLine(line));
  }
  return rows;
}

List<Map<String, dynamic>> _parseOptionLine(String raw) {
  final line = raw.trim();
  if (line.isEmpty) return const <Map<String, dynamic>>[];
  final separator = line.indexOf(RegExp(r'[:=]'));
  final name = (separator < 0 ? line : line.substring(0, separator)).trim();
  if (name.isEmpty) return const <Map<String, dynamic>>[];
  final priceText = separator < 0 ? '0' : line.substring(separator + 1).trim();
  return <Map<String, dynamic>>[
    <String, dynamic>{'name': name, 'priceMinor': _minorFromMajor(priceText)},
  ];
}

int _minorFromMajor(String raw) {
  final value = raw.replaceAll(',', '').trim();
  final match = RegExp(r'^(\d+)(?:\.(\d{1,2}))?$').firstMatch(value);
  if (match == null) return 0;
  final major = int.tryParse(match.group(1)!) ?? 0;
  final fraction = match.group(2);
  final minor = fraction == null ? 0 : int.parse(fraction.padRight(2, '0'));
  return major * 100 + minor;
}

String joinNamePriceOptions(Iterable<Map<String, dynamic>> options) => options
    .map((option) {
      final name = '${option['name'] ?? ''}';
      final minor = (option['priceMinor'] as num?)?.toInt() ?? 0;
      return '$name:${(minor / 100).toStringAsFixed(2)}';
    })
    .where((line) => line.trim().isNotEmpty)
    .join(', ');

/// Optional integer input helper shared by the listing editors.
int? parseOptionalInt(dynamic value) {
  if (value == null) return null;
  if (value is num) return value.toInt();
  final text = '$value'.trim();
  if (text.isEmpty) return null;
  return int.tryParse(text);
}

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

  /// The amount charged. Kept for backward compatibility: the Worker derives
  /// this as `offerPriceMinor ?? originalPriceMinor`.
  final int priceMinor;
  final int originalPriceMinor;
  final int? offerPriceMinor;
  final String currency;
  final bool available;
  final String approvalStatus;
  final String status;

  // Food detail fields. They are optional for non-food services.
  final List<String> ingredients;
  final List<String> allergens;
  final List<Map<String, dynamic>> variations;
  final List<Map<String, dynamic>> addons;
  final int? stock;
  final int? prepTimeMinutes;
  final List<String> mealSchedule;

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
    int? originalPriceMinor,
    this.offerPriceMinor,
    this.currency = 'LKR',
    this.available = true,
    this.approvalStatus = 'pending',
    this.status = 'active',
    this.ingredients = const <String>[],
    this.allergens = const <String>[],
    this.variations = const <Map<String, dynamic>>[],
    this.addons = const <Map<String, dynamic>>[],
    this.stock,
    this.prepTimeMinutes,
    this.mealSchedule = const <String>[],
    this.createdAt,
    this.updatedAt,
  }) : originalPriceMinor = originalPriceMinor ?? priceMinor;

  String get name => title;

  /// Price actually charged to the student.
  int get effectivePriceMinor =>
      offerPriceMinor ?? (originalPriceMinor > 0 ? originalPriceMinor : priceMinor);

  bool get hasOffer => offerPriceMinor != null;

  bool get isApprovedAndAvailable =>
      approvalStatus == 'approved' && available && status == 'active';

  factory ServiceListing.fromJson(Map<String, dynamic> json) {
    final rawPrice = (json['priceMinor'] as num?)?.toInt();
    final original = (json['originalPriceMinor'] as num?)?.toInt() ?? rawPrice ?? 0;
    final offer = (json['offerPriceMinor'] as num?)?.toInt();
    return ServiceListing(
      id: (json['id'] ?? json['documentId'] ?? '') as String,
      serviceKey: (json['serviceKey'] ?? '') as String,
      providerId: (json['providerId'] ?? json['vendorId'] ?? '') as String,
      vendorId: (json['vendorId'] ?? json['providerId'] ?? '') as String,
      universityId: (json['universityId'] ?? '') as String,
      categoryId: (json['categoryId'] ?? '') as String,
      title: (json['title'] ?? json['name'] ?? '') as String,
      description: (json['description'] ?? '') as String,
      imageUrl: (json['imageUrl'] ?? '') as String,
      // The charge price always reflects the offer when one is present.
      priceMinor: offer ?? original,
      originalPriceMinor: original,
      offerPriceMinor: offer,
      currency: (json['currency'] ?? 'LKR') as String,
      available: json['available'] as bool? ?? true,
      approvalStatus: (json['approvalStatus'] ?? 'pending') as String,
      status: (json['status'] ?? 'active') as String,
      ingredients: parseCsvStrings(json['ingredients']),
      allergens: parseCsvStrings(json['allergens']),
      variations: parseNamePriceOptions(json['variations']),
      addons: parseNamePriceOptions(json['addons']),
      stock: parseOptionalInt(json['stock']),
      prepTimeMinutes: parseOptionalInt(json['prepTimeMinutes']),
      mealSchedule: parseCsvStrings(json['mealSchedule']),
      createdAt: parseDate(json['createdAt']),
      updatedAt: parseDate(json['updatedAt']),
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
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
        'originalPriceMinor': originalPriceMinor,
        if (offerPriceMinor != null) 'offerPriceMinor': offerPriceMinor,
        'currency': currency,
        'available': available,
        'approvalStatus': approvalStatus,
        'status': status,
        if (ingredients.isNotEmpty) 'ingredients': ingredients,
        if (allergens.isNotEmpty) 'allergens': allergens,
        if (variations.isNotEmpty) 'variations': variations,
        if (addons.isNotEmpty) 'addons': addons,
        if (stock != null) 'stock': stock,
        if (prepTimeMinutes != null) 'prepTimeMinutes': prepTimeMinutes,
        if (mealSchedule.isNotEmpty) 'mealSchedule': mealSchedule,
      };
}
