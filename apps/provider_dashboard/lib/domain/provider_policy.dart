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
    this.displayName,
  });

  final ProviderAccessState state;
  final String message;
  final String? universityId;
  final List<String> assignedCategoryKeys;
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
    this.isActive = true,
  });

  final String key;
  final String name;
  final IconData icon;
  final bool isActive;

  @override
  String toString() => '$name ($key)';
}

/// Maps assigned keys to live `service_categories` documents. Names always
/// come from Firestore (or a humanized fallback) — never from a raw document ID.
List<ProviderCategory> resolveAssignedCategories(
  Iterable<String> assignedKeys,
  Iterable<Map<String, dynamic>> serviceCategoryDocs,
) {
  final byKey = <String, Map<String, dynamic>>{};
  for (final doc in serviceCategoryDocs) {
    final rawKey = _text(doc['key']) ?? _text(doc['id']);
    if (rawKey == null) continue;
    byKey[canonicalServiceKey(rawKey)] = doc;
  }

  final seen = <String>{};
  final categories = <ProviderCategory>[];
  for (final raw in assignedKeys) {
    final key = canonicalServiceKey(raw);
    if (key.isEmpty || !seen.add(key)) continue;
    final doc = byKey[key];
    final status = _text(doc?['status']) ?? 'active';
    if (status == 'inactive' || status == 'disabled') continue;
    categories.add(ProviderCategory(
      key: key,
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

String? validatePriceInput(String? raw) {
  final value = (raw ?? '').trim().replaceAll(',', '');
  if (value.isEmpty) return 'Enter a price';
  if (!RegExp(r'^\d+(\.\d{1,2})?$').hasMatch(value)) return 'Use a price with up to two decimal places';
  final minor = parsePriceToMinor(value);
  if (minor == null || minor <= 0) return 'Price must be greater than zero';
  if (minor > 100000000000) return 'Price is too large';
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
    required this.currency,
    required this.categoryId,
    required this.imageUrl,
    required this.available,
  });

  final String? id;
  final String serviceKey;
  final String title;
  final String description;
  final int priceMinor;
  final String currency;
  final String categoryId;
  final String imageUrl;
  final bool available;

  factory ListingDraft.fromListing(ServiceListing listing) => ListingDraft(
        id: listing.id,
        serviceKey: canonicalServiceKey(listing.serviceKey),
        title: listing.title,
        description: listing.description,
        priceMinor: listing.priceMinor,
        currency: listing.currency,
        categoryId: listing.categoryId,
        imageUrl: listing.imageUrl,
        available: listing.available,
      );

  ListingDraft copyWith({bool? available, String? title, String? description, int? priceMinor, String? imageUrl, String? categoryId}) => ListingDraft(
        id: id,
        serviceKey: serviceKey,
        title: title ?? this.title,
        description: description ?? this.description,
        priceMinor: priceMinor ?? this.priceMinor,
        currency: currency,
        categoryId: categoryId ?? this.categoryId,
        imageUrl: imageUrl ?? this.imageUrl,
        available: available ?? this.available,
      );

  Map<String, dynamic> toPayload() => <String, dynamic>{
        'serviceKey': serviceKey,
        'title': title,
        'description': description,
        'priceMinor': priceMinor,
        'currency': currency,
        'categoryId': categoryId,
        'imageUrl': imageUrl,
        'available': available,
      };
}
