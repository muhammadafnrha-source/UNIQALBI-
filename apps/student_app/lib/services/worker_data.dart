// Helpers for Worker responses that contain raw Firestore REST documents.
//
// Several Worker endpoints proxy `documents` straight from the Firestore REST
// API, where fields are wrapped (`fields: {'title': {'stringValue': ...}}`).
// The UI consumes flat maps; keeping the conversion here avoids duplicated
// `fields['x']['stringValue']` chains in every screen.
Object? workerValue(Object? value) {
  if (value is! Map) return null;
  final map = Map<String, dynamic>.from(value);
  if (map.containsKey('stringValue')) return map['stringValue'];
  if (map.containsKey('integerValue')) return int.tryParse('${map['integerValue']}') ?? 0;
  if (map.containsKey('doubleValue')) return (map['doubleValue'] as num?)?.toDouble() ?? 0.0;
  if (map.containsKey('booleanValue')) return map['booleanValue'] == true;
  if (map.containsKey('timestampValue')) return map['timestampValue'];
  if (map.containsKey('nullValue')) return null;
  if (map.containsKey('arrayValue')) {
    final values = (map['arrayValue'] as Map?)?['values'] as List? ?? const [];
    return values.map(workerValue).toList();
  }
  if (map.containsKey('mapValue')) {
    final fields = (map['mapValue'] as Map?)?['fields'] as Map? ?? const {};
    return fields.map((key, value) => MapEntry('$key', workerValue(value)));
  }
  return null;
}

/// Converts one REST document to a flat map. Accepts already-flat Worker
/// payloads unchanged so both shapes can be rendered by the same widget.
Map<String, dynamic> workerDoc(Object? document) {
  if (document is! Map) return <String, dynamic>{};
  final map = Map<String, dynamic>.from(document);
  final name = map['name'] as String?;
  final idFromName = name != null && name.contains('/') ? name.split('/').last : null;
  final fields = map['fields'];
  if (fields is! Map) {
    return <String, dynamic>{'id': map['id'] ?? idFromName ?? '', ...map};
  }
  final flat = <String, dynamic>{};
  fields.forEach((key, value) {
    flat['$key'] = workerValue(value);
  });
  return <String, dynamic>{
    'id': flat['id'] ?? map['id'] ?? idFromName ?? '',
    ...flat,
  };
}

List<Map<String, dynamic>> workerDocs(Object? rows) {
  if (rows is! List) return const <Map<String, dynamic>>[];
  return rows.map(workerDoc).where((row) => (row['id'] as String?)?.isNotEmpty == true).toList();
}

int workerMinor(Object? value) =>
    value is num ? value.toInt() : int.tryParse('${value ?? 0}') ?? 0;
