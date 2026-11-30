// Pure provider policy helpers. No Firebase or network calls live here so the
// gate, category filtering and price rules can be unit tested in isolation.
import 'package:flutter/material.dart';
import 'package:uniqalbi_shared_models/shared_models.dart';

enum ProviderAccessState {
  signedOut,
  checking,
  needsUniversity,
  pending,
  suspended,
  unauthorized,
  active,
}

class ProviderGateResult {
  const ProviderGateResult({
    required this.state,
    required this.message,
    this.universityId,
    this.assignedCategoryKeys = const <String>[],
    this.assignedCategoryIds = const <String>[],
    this.displayName,
  });

  final ProviderAccessState state;
  final String message;
  final String? universityId;
  final List<String> assignedCategoryKeys;
  final List<String> assignedCategoryIds;
  final String? displayName;

  bool get isActive => state == ProviderAccessState.active;
}

String? _text(dynamic value) {
  if (value is! String) return null;
  final trimmed = value.trim();
  return trimmed.isEmpty ? null : trimmed;
}

List<String> _stringList(dynamic value) {
  if (value is! List) return const <String>[];
  return value.whereType<String>().map((e) => e.trim()).where((e) => e.isNotEmpty).toList();
}

/// Strict gate used before any provider screen is shown.
///
/// Role must be `provider` in both the freshly refreshed token claims and the
/// Firestore user document. The provider profile must exist, be active and be
/// approved, and a university must be present on the account/profile.
ProviderGateResult evaluateProviderAccess({
  required String? uid,
  required Map<String, dynamic>? claims,
  required Map<String, dynamic>? userDoc,
  required Map<String, dynamic>? providerDoc,
}) {
  if (uid == null || uid.isEmpty) {
    return const ProviderGateResult(state: ProviderAccessState.signedOut, message: 'Sign in to continue.');
  }
  if (claims == null || userDoc == null) {
    return const ProviderGateResult(state: ProviderAccessState.checking, message: 'Checking your provider access…');
  }

  final claimRole = _text(claims['role']);
  final userRole = _text(userDoc['role']);
  if (claimRole != 'provider' || userRole != 'provider') {
    return const ProviderGateResult(
      state: ProviderAccessState.unauthorized,
      message: 'This dashboard is only available to provider accounts.',
    );
  }
  if (claimRole != userRole) {
    return const ProviderGateResult(
      state: ProviderAccessState.unauthorized,
      message: 'Your account role does not match your provider credentials. Ask an administrator to refresh them.',
    );
  }

  final userUniversity = _text(userDoc['universityId']);
  final profileUniversity = _text(providerDoc?['universityId']);
  final claimUniversity = _text(claims['universityId']);
  final university = userUniversity ?? profileUniversity ?? claimUniversity;
  if (university == null) {
    return const ProviderGateResult(
      state: ProviderAccessState.needsUniversity,
      message: 'Choose your university before using the provider dashboard.',
    );
  }
  if (userUniversity != null && profileUniversity != null && userUniversity != profileUniversity) {
    return const ProviderGateResult(
      state: ProviderAccessState.unauthorized,
      message: 'Your university assignment is inconsistent. Contact support.',
    );
  }

  if (providerDoc == null) {
    return const ProviderGateResult(
      state: ProviderAccessState.pending,
      message: 'Your provider application is awaiting admin review.',
    );
  }

  final status = _text(providerDoc['status']) ?? 'pending';
  final approved = providerDoc['approved'] == true;
  if (status == 'suspended' || status == 'disabled') {
    return ProviderGateResult(
      state: ProviderAccessState.suspended,
      message: status == 'suspended'
          ? 'Your provider account is suspended. Contact support for reinstatement.'
          : 'Your provider account has been disabled. Contact support.',
      universityId: university,
    );
  }
  if (status == 'rejected' || status == 'removed') {
    return ProviderGateResult(
      state: ProviderAccessState.unauthorized,
      message: 'Your provider application was not approved. Contact support.',
      universityId: university,
    );
  }
  if (status == 'pending' || !approved) {
    return ProviderGateResult(
      state: ProviderAccessState.pending,
      message: 'Your provider account is pending approval. You will be able to publish listings once approved.',
      universityId: university,
    );
  }
  if (status != 'active') {
    return ProviderGateResult(
      state: ProviderAccessState.unauthorized,
      message: 'Your provider account is not active.',
      universityId: university,
    );
  }

  return ProviderGateResult(
    state: ProviderAccessState.active,
    message: 'Provider access granted.',
    universityId: university,
    assignedCategoryKeys: _stringList(providerDoc['serviceCategoryKeys']),
    assignedCategoryIds: _stringList(providerDoc['serviceCategoryIds']),
    displayName: _text(providerDoc['displayName']) ?? _text(userDoc['displayName']),
  );
}

/// `housing` and `health` are aliases in the public catalog contract.
String canonicalServiceKey(String raw) {
  final key = raw.trim().toLowerCase();
  switch (key) {
    case 'housing':
      return 'accommodation';
    case 'health':
      return 'healthcare';
    default:
      return key;
  }
}

String humanizeServiceKey(String key) {
  final words = canonicalServiceKey(key).split(RegExp(r'[_\s-]+')).where((e) => e.isNotEmpty);
  if (words.isEmpty) return 'Service';
  return words.map((w) => w[0].toUpperCase() + w.substring(1)).join(' ');
}

IconData iconForServiceKey(String key) {
  switch (canonicalServiceKey(key)) {
    case 'food':
      return Icons.restaurant_menu;
    case 'transport':
      return Icons.directions_bus;
    case 'accommodation':
      return Icons.home_work;
    case 'healthcare':
      return Icons.local_hospital;
    case 'jobs':
      return Icons.work;
    case 'community':
      return Icons.groups;
    case 'uniqsnap':
      return Icons.camera_alt;
    case 'kalbi_ai':
      return Icons.smart_toy;
    case 'drone_delivery':
      return Icons.flight;
    default:
      return Icons.category;
  }
}

class ProviderCategory {
  const ProviderCategory({
    required this.key,
    required this.name,
    required this.icon,
    String? id,
    this.isActive = true,
  }) : id = id ?? key;

  /// Firestore document ID from `service_categories`. This is the real
  /// `categoryId` sent on listing create/patch payloads (never a human label).
  final String id;
  final String key;
  final String name;
  final IconData icon;
  final bool isActive;

  @override
  String toString() => '$name ($key)';
}

/// Canonical service keys exposed by the public catalog. Aliases such as
/// `housing`/`health` are handled by [canonicalServiceKey].
const Set<String> supportedServiceKeys = <String>{
  'food',
  'transport',
  'accommodation',
  'healthcare',
  'jobs',
  'community',
  'uniqsnap',
  'kalbi_ai',
  'drone_delivery',
};

/// Maps assigned keys and assigned `serviceCategoryIds` to live
/// `service_categories` documents. Names always come from Firestore (or a
/// humanized fallback) — never from a raw document ID. Unknown assignment ids
/// are ignored so they cannot broaden the visible category list.
List<ProviderCategory> resolveAssignedCategories(
  Iterable<String> assignedKeys,
  Iterable<Map<String, dynamic>> serviceCategoryDocs, {
  Iterable<String> assignedCategoryIds = const <String>[],
}) {
  final byKey = <String, Map<String, dynamic>>{};
  final byId = <String, Map<String, dynamic>>{};
  for (final doc in serviceCategoryDocs) {
    final rawKey = _text(doc['key']) ?? _text(doc['id']);
    if (rawKey == null) continue;
    final key = canonicalServiceKey(rawKey);
    if (key.isNotEmpty && supportedServiceKeys.contains(key)) byKey[key] = doc;
    final id = _text(doc['id']);
    if (id != null && id.isNotEmpty) byId[id] = doc;
  }

  final assigned = <String>{...assignedKeys, ...assignedCategoryIds};
  final seen = <String>{};
  final categories = <ProviderCategory>[];
  for (final raw in assigned) {
    final doc = byId[raw] ?? byKey[canonicalServiceKey(raw)];
    final rawKey = _text(doc?['key']) ?? _text(doc?['id']) ?? raw;
    final key = canonicalServiceKey(rawKey);
    if (key.isEmpty || !supportedServiceKeys.contains(key) || !seen.add(key)) continue;
    final status = _text(doc?['status']) ?? 'active';
    if (status == 'inactive' || status == 'disabled') continue;
    categories.add(ProviderCategory(
      key: key,
      id: _text(doc?['id']) ?? _text(doc?['key']) ?? key,
      name: _text(doc?['name']) ?? humanizeServiceKey(key),
      icon: iconForServiceKey(key),
    ));
  }
  return categories;
}

/// Listings shown to a provider are restricted to their assigned categories.
/// The Worker applies the same restriction server-side; this prevents a stale
/// or tampered client response from exposing another provider's categories.
List<ServiceListing> filterListingsForCategories(
  Iterable<ServiceListing> listings,
  Iterable<ProviderCategory> categories,
) {
  final allowed = categories.map((c) => canonicalServiceKey(c.key)).toSet();
  if (allowed.isEmpty) return const <ServiceListing>[];
  return listings.where((listing) => allowed.contains(canonicalServiceKey(listing.serviceKey))).toList();
}

/// The Worker caps prices at 100,000,000 minor units.
const int maxPriceMinor = 100000000;

String? validatePriceInput(String? raw) {
  final value = (raw ?? '').trim().replaceAll(',', '');
  if (value.isEmpty) return 'Enter a price';
  if (!RegExp(r'^\d+(\.\d{1,2})?$').hasMatch(value)) return 'Use a price with up to two decimal places';
  final minor = parsePriceToMinor(value);
  if (minor == null || minor <= 0) return 'Price must be greater than zero';
  if (minor > maxPriceMinor) return 'Price is too large';
  return null;
}

/// Optional discounted price: blank is allowed, otherwise it must be a valid
/// positive price no greater than the original price.
String? validateOfferPriceInput(String? raw, String? originalRaw) {
  final offer = (raw ?? '').trim();
  if (offer.isEmpty) return null;
  final error = validatePriceInput(offer);
  if (error != null) return error;
  final offerMinor = parsePriceToMinor(offer);
  final originalMinor = parsePriceToMinor(originalRaw ?? '');
  if (offerMinor == null || originalMinor == null) return 'Enter a valid price';
  if (offerMinor > originalMinor) return 'Offer price cannot exceed original price';
  return null;
}

int? parsePriceToMinor(String raw) {
  final value = raw.trim().replaceAll(',', '');
  final match = RegExp(r'^(\d+)(?:\.(\d{1,2}))?$').firstMatch(value);
  if (match == null) return null;
  final major = int.tryParse(match.group(1)!);
  if (major == null) return null;
  final fraction = match.group(2);
  final minor = fraction == null ? 0 : int.parse(fraction.padRight(2, '0'));
  return major * 100 + minor;
}

String formatPrice(int priceMinor, {String currency = 'LKR'}) =>
    '$currency ${(priceMinor / 100).toStringAsFixed(2)}';

String approvalStatusLabel(String status) {
  switch (status.toLowerCase()) {
    case 'approved':
      return 'Approved';
    case 'pending':
      return 'Pending review';
    case 'rejected':
      return 'Rejected';
    case 'disabled':
      return 'Disabled';
    case 'removed':
      return 'Removed';
    default:
      return humanizeServiceKey(status);
  }
}

/// Only editable listing fields are sent. Moderation, ownership and university
/// fields are deliberately absent — the Worker owns those.
class ListingDraft {
  const ListingDraft({
    this.id,
    required this.serviceKey,
    required this.title,
    required this.description,
    required this.priceMinor,
    int? originalPriceMinor,
    this.offerPriceMinor,
    required this.currency,
    required this.categoryId,
    required this.imageUrl,
    required this.available,
    this.ingredients = const <String>[],
    this.allergens = const <String>[],
    this.variations = const <Map<String, dynamic>>[],
    this.addons = const <Map<String, dynamic>>[],
    this.stock,
    this.prepTimeMinutes,
    this.mealSchedule = const <String>[],
  }) : originalPriceMinor = originalPriceMinor ?? priceMinor;

  final String? id;
  final String serviceKey;
  final String title;
  final String description;

  /// Effective charge price; the Worker derives it from the prices below.
  final int priceMinor;
  final int originalPriceMinor;
  final int? offerPriceMinor;
  final String currency;
  final String categoryId;
  final String imageUrl;
  final bool available;

  final List<String> ingredients;
  final List<String> allergens;
  final List<Map<String, dynamic>> variations;
  final List<Map<String, dynamic>> addons;
  final int? stock;
  final int? prepTimeMinutes;
  final List<String> mealSchedule;

  bool get isFood => canonicalServiceKey(serviceKey) == 'food';

  factory ListingDraft.fromListing(ServiceListing listing) => ListingDraft(
        id: listing.id,
        serviceKey: canonicalServiceKey(listing.serviceKey),
        title: listing.title,
        description: listing.description,
        priceMinor: listing.effectivePriceMinor,
        originalPriceMinor: listing.originalPriceMinor,
        offerPriceMinor: listing.offerPriceMinor,
        currency: listing.currency,
        categoryId: listing.categoryId,
        imageUrl: listing.imageUrl,
        available: listing.available,
        ingredients: listing.ingredients,
        allergens: listing.allergens,
        variations: listing.variations,
        addons: listing.addons,
        stock: listing.stock,
        prepTimeMinutes: listing.prepTimeMinutes,
        mealSchedule: listing.mealSchedule,
      );

  ListingDraft copyWith({
    bool? available,
    String? title,
    String? description,
    int? priceMinor,
    int? originalPriceMinor,
    int? offerPriceMinor,
    bool clearOfferPrice = false,
    String? imageUrl,
    String? categoryId,
  }) =>
      ListingDraft(
        id: id,
        serviceKey: serviceKey,
        title: title ?? this.title,
        description: description ?? this.description,
        priceMinor: priceMinor ?? this.priceMinor,
        originalPriceMinor: originalPriceMinor ?? this.originalPriceMinor,
        offerPriceMinor:
            clearOfferPrice ? null : (offerPriceMinor ?? this.offerPriceMinor),
        currency: currency,
        categoryId: categoryId ?? this.categoryId,
        imageUrl: imageUrl ?? this.imageUrl,
        available: available ?? this.available,
        ingredients: ingredients,
        allergens: allergens,
        variations: variations,
        addons: addons,
        stock: stock,
        prepTimeMinutes: prepTimeMinutes,
        mealSchedule: mealSchedule,
      );

  Map<String, dynamic> toPayload() => <String, dynamic>{
        'serviceKey': serviceKey,
        'title': title,
        'description': description,
        'imageUrl': imageUrl,
        'categoryId': categoryId,
        'available': available,
        'currency': currency,
        'originalPriceMinor': originalPriceMinor,
        if (offerPriceMinor != null) 'offerPriceMinor': offerPriceMinor,
        // Retained for older Worker deployments; the server recomputes it.
        'priceMinor': priceMinor,
        if (isFood) ...<String, dynamic>{
          'ingredients': ingredients,
          'allergens': allergens,
          'variations': variations,
          'addons': addons,
          'mealSchedule': mealSchedule,
          if (stock != null) 'stock': stock,
          if (prepTimeMinutes != null) 'prepTimeMinutes': prepTimeMinutes,
        },
      };
}
