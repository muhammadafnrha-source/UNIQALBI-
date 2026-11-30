import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:uniqalbi_design_system/design_system.dart';
import 'package:uniqalbi_shared_models/shared_models.dart';

import '../api/worker_api_client.dart';
import '../domain/provider_policy.dart';
import 'overview_tab.dart';
import 'profile_tab.dart';
import 'listings_tab.dart';
import 'provider_orders_tab.dart';

class ProviderData {
  const ProviderData({required this.profile, required this.listings});

  final ProviderProfile profile;
  final List<ServiceListing> listings;
}

class ProviderShell extends StatefulWidget {
  const ProviderShell({
    super.key,
    required this.api,
    required this.uid,
    required this.gate,
    required this.onSignOut,
    this.themeMode = ThemeMode.system,
    this.onThemeModeChanged,
  });

  final WorkerApiClient api;
  final String uid;
  final ProviderGateResult gate;
  final VoidCallback onSignOut;
  final ThemeMode themeMode;
  final ValueChanged<ThemeMode>? onThemeModeChanged;

  @override
  State<ProviderShell> createState() => _ProviderShellState();
}

class _ProviderShellState extends State<ProviderShell> {
  int _index = 0;
  late Future<ProviderData> _dataFuture;

  @override
  void initState() {
    super.initState();
    _dataFuture = _load();
  }

  Future<ProviderData> _load() async {
    final results = await Future.wait<dynamic>([
      widget.api.getProviderMe(),
      widget.api.getProviderListings(),
    ]);
    return ProviderData(profile: results[0] as ProviderProfile, listings: (results[1] as List).cast<ServiceListing>());
  }

  void _refresh() => setState(() => _dataFuture = _load());

  PreferredSizeWidget _appBar() => GlassAppBar(
        title: 'Provider Dashboard',
        actions: [
          IconButton(
            tooltip: 'Toggle theme',
            icon: Icon(widget.themeMode == ThemeMode.dark ? Icons.light_mode_outlined : Icons.dark_mode_outlined),
            onPressed: () {
              final next = widget.themeMode == ThemeMode.dark ? ThemeMode.light : ThemeMode.dark;
              widget.onThemeModeChanged?.call(next);
            },
          ),
          IconButton(tooltip: 'Sign out', onPressed: widget.onSignOut, icon: const Icon(Icons.logout)),
        ],
      );

  Widget _gateError(Object error) {
    return Scaffold(
      appBar: _appBar(),
      body: ErrorState(
        message: 'Could not load provider data: $error',
        onRetry: _refresh,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<ProviderData>(
      future: _dataFuture,
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return Scaffold(appBar: _appBar(), body: const LoadingState());
        }
        if (snapshot.hasError || !snapshot.hasData) {
          return _gateError(snapshot.error ?? 'No data returned');
        }
        final data = snapshot.data!;
        return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
          stream: FirebaseFirestore.instance
              .collection('service_categories')
              .where('status', isEqualTo: 'active')
              .snapshots(),
          builder: (context, categorySnapshot) {
            if (categorySnapshot.hasError) {
              return _gateError('Service categories unavailable: ${categorySnapshot.error}');
            }
            if (!categorySnapshot.hasData) {
              return Scaffold(appBar: _appBar(), body: const LoadingState());
            }
            final docs = categorySnapshot.data!.docs
                .map((doc) => <String, dynamic>{...doc.data(), 'id': doc.id})
                .toList();
            final categories = resolveAssignedCategories(
              <String>{
                ...widget.gate.assignedCategoryKeys,
                ...data.profile.serviceCategoryKeys,
              },
              docs,
              assignedCategoryIds: <String>{
                ...widget.gate.assignedCategoryIds,
              },
            );
            if (categories.isEmpty) {
              return Scaffold(
                appBar: _appBar(),
                body: const EmptyState(
                  title: 'No service categories assigned',
                  subtitle: 'Ask an administrator to assign categories to your provider account.',
                  icon: Icons.category_outlined,
                ),
              );
            }
            final listings = filterListingsForCategories(data.listings, categories);
            return AdaptiveScaffold(
              appBar: _appBar(),
              currentIndex: _index,
              onNavTap: (index) => setState(() => _index = index),
              navItems: const [
                GlassNavItem(Icons.dashboard_outlined, 'Overview'),
                GlassNavItem(Icons.list_alt_outlined, 'Listings'),
                GlassNavItem(Icons.receipt_long_outlined, 'Orders'),
                GlassNavItem(Icons.person_outline, 'Profile'),
              ],
              body: IndexedStack(
                index: _index,
                children: [
                  ProviderOverviewTab(
                    api: widget.api,
                    uid: widget.uid,
                    profile: data.profile,
                    categories: categories,
                    listings: listings,
                  ),
                  ProviderListingsTab(
                    api: widget.api,
                    uid: widget.uid,
                    categories: categories,
                    listings: listings,
                    onChanged: _refresh,
                  ),
                  ProviderOrdersTab(
                    api: widget.api,
                    categories: categories,
                  ),
                  ProviderProfileTab(
                    api: widget.api,
                    profile: data.profile,
                    displayName: widget.gate.displayName ?? data.profile.displayName,
                    universityId: widget.gate.universityId ?? data.profile.universityId,
                    categories: categories,
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  }
}
