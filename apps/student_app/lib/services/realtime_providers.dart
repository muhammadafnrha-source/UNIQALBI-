// Direct Firestore snapshots for all admin-to-student data.
//
// These streams never poll and never use a cache TTL: any Worker/Admin write is
// pushed to every signed-in student by Firestore. Queries that would need a
// composite index are sorted in memory where possible so a missing index does
// not silently empty the UI (see the deployment gaps in the final report).
import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uniqalbi_shared_models/shared_models.dart';

import '../features/university/university_providers.dart';
import '../utils/app_helpers.dart';
import 'uniqsnap_service.dart';

/// Adds the document id to the payload so shared models built from a Worker
/// response and models built from a Firestore snapshot behave identically.
Map<String, dynamic> snapshotData(DocumentSnapshot<Map<String, dynamic>> doc) {
  return <String, dynamic>{...?doc.data(), 'id': doc.id};
}

List<DocumentSnapshot<Map<String, dynamic>>> newestFirst(
  QuerySnapshot<Map<String, dynamic>> snapshot,
) {
  final docs = snapshot.docs.toList();
  docs.sort((a, b) {
    final left = parseDate(snapshotData(a)['createdAt']) ?? DateTime.fromMillisecondsSinceEpoch(0);
    final right = parseDate(snapshotData(b)['createdAt']) ?? DateTime.fromMillisecondsSinceEpoch(0);
    return right.compareTo(left);
  });
  return docs;
}

final serviceCategoriesStreamProvider = StreamProvider<List<ServiceCategory>>((ref) {
  return FirebaseFirestore.instance.collection('service_categories').snapshots().map((snapshot) {
    final categories = snapshot.docs
        .map(snapshotData)
        .map(ServiceCategory.fromJson)
        .where((category) => category.status == 'active' && category.key.isNotEmpty)
        .toList();
    categories.sort((a, b) {
      final byOrder = a.order.compareTo(b.order);
      return byOrder != 0 ? byOrder : a.name.toLowerCase().compareTo(b.name.toLowerCase());
    });
    return categories;
  });
});

final foodCategoriesStreamProvider = StreamProvider<List<FoodCategory>>((ref) {
  return FirebaseFirestore.instance.collection('food_categories').snapshots().map((snapshot) {
    final categories = snapshot.docs
        .map(snapshotData)
        .map(FoodCategory.fromJson)
        .where((category) => category.status == 'active')
        .toList();
    categories.sort((a, b) {
      final byOrder = a.order.compareTo(b.order);
      return byOrder != 0 ? byOrder : a.name.toLowerCase().compareTo(b.name.toLowerCase());
    });
    return categories;
  });
});

/// Student-visible listing query described by the v2 contract.
final serviceListingsStreamProvider =
    StreamProvider.family<List<ServiceListing>, ({String serviceKey, String universityId})>((ref, query) {
  if (query.serviceKey.isEmpty || query.universityId.isEmpty) {
    return Stream.value(const <ServiceListing>[]);
  }
  return FirebaseFirestore.instance
      .collection('service_listings')
      .where('serviceKey', isEqualTo: query.serviceKey)
      .where('universityId', isEqualTo: query.universityId)
      .where('approvalStatus', isEqualTo: 'approved')
      .where('available', isEqualTo: true)
      .snapshots()
      .map((snapshot) {
    final listings = snapshot.docs
        .map(snapshotData)
        .map(ServiceListing.fromJson)
        .where((listing) =>
            listing.approvalStatus == 'approved' && listing.available && listing.status != 'removed')
        .toList();
    listings.sort((a, b) => a.title.toLowerCase().compareTo(b.title.toLowerCase()));
    return listings;
  });
});

/// Detail route (`/food/:id`) reads the live listing document so approval and
/// availability changes show up even when the list filter has not been opened.
final serviceListingDocProvider = StreamProvider.family<ServiceListing?, String>((ref, id) {
  if (id.isEmpty) return Stream.value(null);
  return FirebaseFirestore.instance.collection('service_listings').doc(id).snapshots().map((doc) {
    if (!doc.exists) return null;
    final listing = ServiceListing.fromJson(snapshotData(doc));
    return listing.approvalStatus == 'approved' && listing.available ? listing : null;
  });
});

final activeBannersStreamProvider = StreamProvider<List<BannerItem>>((ref) {
  // The security rules only expose active banners; the query must match so a
  // single inactive banner cannot make the whole collection read permission-denied.
  return FirebaseFirestore.instance
      .collection('banners')
      .where('status', isEqualTo: 'active')
      .snapshots()
      .map((snapshot) {
    final banners = snapshot.docs
        .map(snapshotData)
        .map(BannerItem.fromJson)
        .where((banner) => banner.status == 'active')
        .toList();
    banners.sort((a, b) => a.order.compareTo(b.order));
    return banners;
  });
});

final publishedAnnouncementsStreamProvider = StreamProvider<List<Announcement>>((ref) {
  // Rules expose only published announcements. Filtering in the query (not
  // just in .map) is required; otherwise one draft denies the entire read.
  return FirebaseFirestore.instance
      .collection('announcements')
      .where('status', isEqualTo: 'published')
      .snapshots()
      .map((snapshot) {
    final announcements = snapshot.docs
        .map(snapshotData)
        .map(Announcement.fromJson)
        .where((announcement) => announcement.status == 'published')
        .toList();
    announcements.sort((a, b) {
      final priority = b.priority.compareTo(a.priority);
      if (priority != 0) return priority;
      final left = a.publishedAt ?? DateTime.fromMillisecondsSinceEpoch(0);
      final right = b.publishedAt ?? DateTime.fromMillisecondsSinceEpoch(0);
      return right.compareTo(left);
    });
    return announcements;
  });
});

/// Same-university feed. `status` is also enforced client-side in case legacy
/// documents are visible through the collection rule.
final communityPostsStreamProvider =
    StreamProvider.family<List<Map<String, dynamic>>, String>((ref, universityId) {
  if (universityId.isEmpty) return Stream.value(const <Map<String, dynamic>>[]);
  final scope = communityScopeFor(universityId);
  return FirebaseFirestore.instance
      .collection('${scope['collection']}')
      .where('${scope['field']}', isEqualTo: scope['value'])
      .snapshots()
      .map((snapshot) => newestFirst(snapshot)
          .where((doc) => snapshotData(doc)['status'] == 'published')
          .map(snapshotData)
          .toList());
});

final communityCommentsStreamProvider =
    StreamProvider.family<List<Map<String, dynamic>>, String>((ref, postId) {
  final universityId = ref.watch(currentUserDocProvider).value?.data()?['universityId'] as String? ?? '';
  if (postId.isEmpty || universityId.isEmpty) {
    return Stream.value(const <Map<String, dynamic>>[]);
  }
  // Rules permit comments from the signed-in university only. The query has to
  // include that constraint; a postId-only read can match another tenant and is
  // rejected by Firestore before any document is returned.
  return FirebaseFirestore.instance
      .collection('community_comments')
      .where('postId', isEqualTo: postId)
      .where('universityId', isEqualTo: universityId)
      .snapshots()
      .map((snapshot) {
    final comments = snapshot.docs
        .map(snapshotData)
        .where((data) => data['status'] == null || data['status'] == 'published')
        .toList();
    comments.sort((a, b) {
      final left = parseDate(a['createdAt']) ?? DateTime.fromMillisecondsSinceEpoch(0);
      final right = parseDate(b['createdAt']) ?? DateTime.fromMillisecondsSinceEpoch(0);
      return left.compareTo(right);
    });
    return comments;
  });
});

final communityReactionsStreamProvider =
    StreamProvider.family<List<Map<String, dynamic>>, String>((ref, postId) {
  final universityId = ref.watch(currentUserDocProvider).value?.data()?['universityId'] as String? ?? '';
  if (postId.isEmpty || universityId.isEmpty) {
    return Stream.value(const <Map<String, dynamic>>[]);
  }
  // Reaction docs are owner-only for writes, but reads are tenant-scoped by the
  // post's university. Include the tenant filter so the snapshot is allowed.
  return FirebaseFirestore.instance
      .collection('community_reactions')
      .where('postId', isEqualTo: postId)
      .where('universityId', isEqualTo: universityId)
      .snapshots()
      .map((snapshot) => snapshot.docs.map(snapshotData).toList());
});

final ownNotificationsStreamProvider = StreamProvider<List<AppNotification>>((ref) {
  final uid = ref.watch(authUidProvider).value;
  if (uid == null) return Stream.value(const <AppNotification>[]);
  return FirebaseFirestore.instance
      .collection('notifications')
      .where('userId', isEqualTo: uid)
      .snapshots()
      .map((snapshot) => newestFirst(snapshot)
          .map(snapshotData)
          .map(AppNotification.fromJson)
          .toList());
});

/// University-scoped, active UniqSnap stories. Metadata comes from Firestore;
/// media stays in ephemeral R2 and is fetched only through a short-lived signed
/// URL issued by `/api/uniqsnap/:id/open`. Expired snaps are filtered on the
/// client as well, so a lagging Worker cleanup cannot keep them in the tray.
final uniqsnapInboxStreamProvider = StreamProvider<List<UniqSnap>>((ref) {
  final uid = ref.watch(authUidProvider).value;
  final universityId =
      ref.watch(currentUserDocProvider).value?.data()?['universityId'] as String? ?? '';
  if (uid == null || universityId.isEmpty) {
    return Stream.value(const <UniqSnap>[]);
  }
  return FirebaseFirestore.instance
      .collection('uniqsnap')
      .where('universityId', isEqualTo: universityId)
      .where('status', isEqualTo: 'active')
      .orderBy('createdAt', descending: true)
      .snapshots()
      .map((snapshot) {
    final now = DateTime.now();
    final visible = snapshot.docs.where((doc) {
      final data = snapshotData(doc);
      return uniqSnapVisible(data, now) && '${data['deletionStatus'] ?? ''}' != 'deleted';
    }).toList();
    visible.sort((a, b) {
      final left = parseSnapDate(snapshotData(a)['createdAt']) ?? DateTime.fromMillisecondsSinceEpoch(0);
      final right = parseSnapDate(snapshotData(b)['createdAt']) ?? DateTime.fromMillisecondsSinceEpoch(0);
      return right.compareTo(left);
    });
    return visible.map((doc) {
      final data = snapshotData(doc);
      // Firestore Timestamps are normalised to ISO strings for the shared model.
      final normalised = <String, dynamic>{
        ...data,
        'id': '${data['id'] ?? doc.id}',
        'senderId': '${data['senderId'] ?? ''}',
        'recipientId': '${data['recipientId'] ?? ''}',
        'expiresAt': (parseSnapDate(data['expiresAt']) ?? now.add(const Duration(hours: 24)))
            .toIso8601String(),
        'createdAt': (parseSnapDate(data['createdAt']) ?? now).toIso8601String(),
        'isOwn': data['senderId'] == uid,
      };
      return UniqSnap.fromJson(normalised);
    }).toList();
  });
});

/// Ids of active snaps already viewed by the signed-in student. The screen
/// combines this stream with the story feed to hide viewed snaps immediately.
final uniqsnapViewsStreamProvider = StreamProvider<Set<String>>((ref) {
  final uid = ref.watch(authUidProvider).value;
  if (uid == null) return Stream.value(const <String>{});

  Stream<Set<String>> views() async* {
    try {
      await for (final snapshot in FirebaseFirestore.instance
          .collection('uniqsnap_views')
          .where('viewerId', isEqualTo: uid)
          .snapshots()) {
        yield snapshot.docs
            .map((doc) => '${doc.data()['snapId'] ?? ''}')
            .where((id) => id.isNotEmpty)
            .toSet();
      }
    } catch (_) {
      // Rules or a missing index can reject the collection query. Fall back to
      // deterministic per-snap document reads in the service.
      final service = ref.read(uniqsnapServiceProvider);
      var ids = ref.read(uniqsnapInboxStreamProvider).value
              ?.map((snap) => snap.id)
              .toList() ??
          <String>[];
      if (ids.isEmpty) {
        try {
          ids = (await service.feed())
              .map((snap) => '${snap['id'] ?? ''}')
              .where((id) => id.isNotEmpty)
              .toList();
        } catch (_) {
          ids = <String>[];
        }
      }
      yield await service.viewedSnapIds(uid, ids);
    }
  }

  return views();
});
