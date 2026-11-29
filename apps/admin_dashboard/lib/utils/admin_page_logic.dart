// Pure helpers shared by admin pages. Kept free of Firebase/Widget dependencies
// so targeting, filtering and config parsing can be unit tested.
import 'dart:convert';

/// Contract lifecycle values. These are validated by the Worker; the UI only
/// uses them to render controls and must never trust them for authorization.
const lifecycleStatuses = <String>[
  'active',
  'inactive',
  'pending',
  'approved',
  'rejected',
  'disabled',
  'removed',
  'published',
  'draft',
];

const listingApprovalStatuses = <String>[
  'pending',
  'approved',
  'rejected',
  'disabled',
  'removed',
];

const moderationStatuses = <String>[
  'pending',
  'escalated',
  'flagged',
  'reported',
  'actioned',
  'dismissed',
  'resolved',
  'hidden',
  'restricted',
  'removed',
  'all',
];

bool stringListContains(List<dynamic> values, String needle) =>
    values.whereType<String>().contains(needle);

/// Empty targeting lists mean "all universities" in the v2 contract.
bool documentTargetsUniversity(Map<String, dynamic> doc, String? universityId) {
  if (universityId == null || universityId.isEmpty) return true;
  final direct = doc['universityId'];
  if (direct is String && direct.isNotEmpty) return direct == universityId;
  final targeted = doc['universityIds'];
  if (targeted is List) {
    if (targeted.isEmpty) return true;
    return stringListContains(targeted, universityId);
  }
  return true;
}

List<String> stringListFrom(dynamic value) {
  if (value is List) return value.whereType<String>().toList();
  if (value is String && value.isNotEmpty) return <String>[value];
  return const <String>[];
}

String textOf(Map<String, dynamic> doc, List<String> keys) {
  for (final key in keys) {
    final value = doc[key];
    if (value != null) return '$value';
  }
  return '';
}

bool matchesTextSearch(Map<String, dynamic> doc, String query, List<String> keys) {
  if (query.trim().isEmpty) return true;
  final haystack = keys.map((key) => textOf(doc, <String>[key])).join(' ').toLowerCase();
  return haystack.contains(query.trim().toLowerCase());
}

/// Common client-side filter used by listing/moderation pages after the Worker
/// applies its own university and status scope to the response.
List<Map<String, dynamic>> filterAdminDocuments({
  required List<Map<String, dynamic>> documents,
  String? query,
  String? universityId,
  String? status,
  String? approvalStatus,
  List<String> searchKeys = const <String>['title', 'name', 'id', 'reason', 'content'],
}) {
  return documents.where((doc) {
    if (!documentTargetsUniversity(doc, universityId)) return false;
    if (status != null && status.isNotEmpty && status != 'all') {
      if ('${doc['status'] ?? ''}' != status) return false;
    }
    if (approvalStatus != null && approvalStatus.isNotEmpty && approvalStatus != 'all') {
      if ('${doc['approvalStatus'] ?? ''}' != approvalStatus) return false;
    }
    return matchesTextSearch(doc, query ?? '', searchKeys);
  }).toList();
}

String displayDate(Object? value) {
  if (value == null) return '—';
  if (value is DateTime) return value.toLocal().toString().split('.').first;
  final parsed = DateTime.tryParse('$value');
  if (parsed != null) return parsed.toLocal().toString().split('.').first;
  return '$value';
}

String labelFor(String value) {
  final words = value.replaceAll('_', ' ').trim();
  if (words.isEmpty) return words;
  return words[0].toUpperCase() + words.substring(1);
}

/// Converts config values to editable strings without losing their type.
Map<String, String> configFieldStrings(Map<String, dynamic> values) => values.map(
      (key, value) => MapEntry(key, value is List || value is Map ? jsonEncode(value) : '$value'),
    );

dynamic parseConfigField(String raw, {required dynamic original}) {
  if (original is bool) {
    final normalized = raw.trim().toLowerCase();
    if (normalized == 'true' || normalized == '1' || normalized == 'yes') return true;
    if (normalized == 'false' || normalized == '0' || normalized == 'no') return false;
    return original;
  }
  if (original is num) return num.tryParse(raw.trim()) ?? original;
  if (original is List || original is Map) {
    try {
      return jsonDecode(raw.trim());
    } catch (_) {
      return original;
    }
  }
  return raw;
}

/// Never echo credentials back into a document payload.
Map<String, dynamic> stripSecrets(Map<String, dynamic> data) {
  final blocked = <String>{'password', 'temporarypassword', 'newpassword', 'secret'};
  return data..removeWhere((key, value) => blocked.contains(key.toLowerCase()));
}
