import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:uniqalbi_design_system/design_system.dart';
import 'package:uniqalbi_shared_models/shared_models.dart';

import '../api/worker_api_client.dart';
import '../domain/provider_policy.dart';
import 'provider_widgets.dart';

class ProviderOverviewTab extends StatelessWidget {
  const ProviderOverviewTab({
    super.key,
    required this.api,
    required this.uid,
    required this.profile,
    required this.categories,
    required this.listings,
  });

  final WorkerApiClient api;
  final String uid;
  final ProviderProfile profile;
  final List<ProviderCategory> categories;
  final List<ServiceListing> listings;

  @override
  Widget build(BuildContext context) {
    final pending = listings.where((listing) => listing.approvalStatus == 'pending').length;
    final needsAttention = listings.where((listing) =>
        listing.approvalStatus == 'rejected' || listing.approvalStatus == 'removed').length;

    return SingleChildScrollView(
      padding: const EdgeInsets.all(20),
      child: ResponsiveContent(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Welcome, ${profile.displayName.isNotEmpty ? profile.displayName : 'Provider'}',
              style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 6),
            UniversityLabel(universityId: profile.universityId),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [for (final category in categories) Chip(label: Text(category.name), avatar: Icon(category.icon, size: 18))],
            ),
            const SizedBox(height: 24),
            StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
              stream: FirebaseFirestore.instance
                  .collection('service_listings')
                  .where('providerId', isEqualTo: uid)
                  .where('approvalStatus', isEqualTo: 'approved')
                  .snapshots(),
              builder: (context, snapshot) {
                final approved = snapshot.data?.docs.length ?? 0;
                final approvedSubtitle = snapshot.hasError ? 'Live count unavailable' : 'Live approved listings';
                return Wrap(
                  spacing: 16,
                  runSpacing: 16,
                  children: [
                    StatCard(icon: Icons.inventory_2_outlined, value: '${listings.length}', label: 'Your listings'),
                    StatCard(icon: Icons.check_circle_outline, value: '$approved', label: approvedSubtitle),
                    StatCard(icon: Icons.hourglass_top, value: '$pending', label: 'Pending review'),
                    StatCard(icon: Icons.category_outlined, value: '${categories.length}', label: 'Assigned categories'),
                  ],
                );
              },
            ),
            const SizedBox(height: 24),
            GlassCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('Moderation overview', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
                  const SizedBox(height: 12),
                  Text('$needsAttention listing(s) need attention after review.'),
                  const SizedBox(height: 12),
                  if (listings.isEmpty)
                    const EmptyState(title: 'No listings yet', subtitle: 'Create your first listing in the Listings tab', icon: Icons.list_alt_outlined)
                  else
                    ...listings.take(5).map(
                          (listing) => ListTile(
                            contentPadding: EdgeInsets.zero,
                            leading: Icon(_iconForListing(listing, categories)),
                            title: Text(listing.title, maxLines: 1, overflow: TextOverflow.ellipsis),
                            subtitle: Text(formatPrice(listing.priceMinor, currency: listing.currency)),
                            trailing: ModerationStatusChip(status: listing.approvalStatus),
                          ),
                        ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

IconData _iconForListing(ServiceListing listing, List<ProviderCategory> categories) {
  final matching = categories
      .where((category) => category.key == canonicalServiceKey(listing.serviceKey))
      .map((category) => category.icon)
      .toList();
  return matching.isEmpty ? Icons.list_alt_outlined : matching.first;
}
