// Realtime university catalog and student university selection.
//
// The Student App listens directly to Firestore snapshots so a university
// created by an Admin Dashboard appears on every signed-in device immediately,
// with no polling, cache TTL, or app restart.
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uniqalbi_api_client/api_client.dart';
import 'package:uniqalbi_shared_models/shared_models.dart';

import '../../services/api_client_provider.dart';

String? _string(Map<String, dynamic> data, String key) {
  final value = data[key];
  if (value is String && value.isNotEmpty) return value;
  return null;
}

University universityFromData(String documentId, Map<String, dynamic> data) {
  final domains = data['emailDomains'];
  return University(
    id: _string(data, 'id') ?? documentId,
    name: _string(data, 'name') ?? '',
    slug: _string(data, 'slug') ?? '',
    logoUrl: _string(data, 'logoUrl'),
    bannerUrl: _string(data, 'bannerUrl'),
    description: _string(data, 'description'),
    status: _string(data, 'status') ?? 'active',
    emailDomains: domains is List
        ? domains.whereType<String>().toList()
        : const <String>[],
  );
}

University universityFromDoc(DocumentSnapshot<Map<String, dynamic>> doc) =>
    universityFromData(doc.id, doc.data() ?? const <String, dynamic>{});

/// Live list of active universities. Firestore `snapshots()` pushes changes
/// from the Admin Dashboard to all students in real time.
final universitiesStreamProvider = StreamProvider<List<University>>((ref) {
  return FirebaseFirestore.instance
      .collection('universities')
      .snapshots()
      .map((snapshot) {
    final universities = snapshot.docs
        .map(universityFromDoc)
        .where((u) => u.status != 'inactive' && u.name.isNotEmpty)
        .toList()
      ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    return universities;
  });
});

final authUidProvider = StreamProvider<String?>((ref) {
  return FirebaseAuth.instance.authStateChanges().map((user) => user?.uid);
});

/// Live `users/{uid}` document for the signed-in student. Rebuilt whenever the
/// signed-in user changes, so selection updates propagate immediately.
final currentUserDocProvider =
    StreamProvider<DocumentSnapshot<Map<String, dynamic>>?>((ref) {
  final uid = ref.watch(authUidProvider).value;
  if (uid == null) return Stream.value(null);
  return FirebaseFirestore.instance.collection('users').doc(uid).snapshots();
});

/// Display name for the greeting. The live user document wins; the Auth profile
/// is a fallback for accounts whose Firestore document has not been created yet.
final currentDisplayNameProvider = Provider<String?>((ref) {
  final docName = ref.watch(currentUserDocProvider).value?.data()?['displayName'] as String?;
  if (docName != null && docName.trim().isNotEmpty) return docName;
  try {
    return FirebaseAuth.instance.currentUser?.displayName;
  } catch (_) {
    return null;
  }
});

/// The university the student selected, resolved from the live catalog.
final selectedUniversityProvider = Provider<AsyncValue<University?>>((ref) {
  final user = ref.watch(currentUserDocProvider);
  final universities = ref.watch(universitiesStreamProvider);

  if (user.isLoading || universities.isLoading) {
    return const AsyncValue<University?>.loading();
  }
  final error = user.error ?? universities.error;
  if (error != null) {
    return AsyncValue<University?>.error(error, StackTrace.current);
  }

  final universityId = user.value?.data()?['universityId'] as String?;
  if (universityId == null) return const AsyncValue<University?>.data(null);

  for (final university in universities.value ?? const <University>[]) {
    if (university.id == universityId) {
      return AsyncValue<University?>.data(university);
    }
  }
  return const AsyncValue<University?>.data(null);
});

class UniversityRepository {
  UniversityRepository(this._api);

  final ApiClient _api;

  /// Persist the selection through the Worker, which validates that the target
  /// university exists and is active before privileged-updating the user doc.
  Future<void> selectUniversity(String universityId) async {
    await _api.patch('/api/me', data: {'universityId': universityId});
  }
}

final universityRepositoryProvider = Provider<UniversityRepository>((ref) {
  return UniversityRepository(ref.read(apiClientProvider));
});
