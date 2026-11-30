// apps/student_app/lib/features/home/home_screen.dart
import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:uniqalbi_design_system/design_system.dart';
import 'package:uniqalbi_shared_models/shared_models.dart';

import '../../services/realtime_providers.dart';
import '../../utils/app_helpers.dart';
import '../services/services_screen.dart';
import '../university/university_providers.dart';

class HomeScreen extends ConsumerStatefulWidget {
  const HomeScreen({super.key});

  @override
  ConsumerState<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends ConsumerState<HomeScreen> with SingleTickerProviderStateMixin {
  int _index = 0;
  final PageController _bannerPageController = PageController();
  late final AnimationController _glowController;
  late final Animation<double> _glowAnimation;

  static const _items = [
    GlassNavItem(Icons.home_rounded, 'Home'),
    GlassNavItem(Icons.grid_view_rounded, 'Services'),
    GlassNavItem(Icons.camera_alt_rounded, 'UniqSnap'),
    GlassNavItem(Icons.forum_rounded, 'Community'),
    GlassNavItem(Icons.person_rounded, 'Profile'),
  ];

  @override
  void initState() {
    super.initState();
    _glowController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1800),
    );
    _glowAnimation = CurvedAnimation(parent: _glowController, curve: Curves.easeInOut);
    // Inherited widgets (MediaQuery / TickerMode) are only safe in build().
    _glowController.repeat(reverse: true);
  }

  static bool _reduceMotion(BuildContext context) =>
      MediaQuery.maybeDisableAnimationsOf(context) ?? false;

  @override
  void dispose() {
    _glowController.dispose();
    _bannerPageController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final unread = ref.watch(ownNotificationsStreamProvider).value
        ?.where((notification) => !notification.read)
        .length ?? 0;
    if (_reduceMotion(context) || !TickerMode.of(context)) {
      if (_glowController.isAnimating) _glowController.stop();
    } else if (!_glowController.isAnimating) {
      _glowController.repeat(reverse: true);
    }
    return AdaptiveScaffold(
      currentIndex: _index,
      onNavTap: (i) {
        if (i == _index) return;
        setState(() => _index = i);
        switch (i) {
          case 0:
            context.go('/home');
          case 1:
            context.go('/services');
          case 2:
            context.go('/uniqsnap/camera');
          case 3:
            context.go('/community');
          case 4:
            context.go('/profile');
        }
      },
      navItems: _items,
      appBar: GlassAppBar(
        title: 'UniQalbi',
        leading: Padding(
          padding: const EdgeInsets.all(8),
          child: Container(
            padding: const EdgeInsets.all(2),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: AppColors.primaryOrange.withValues(alpha: 0.65), width: 1.5),
            ),
            child: const UniQalbiLogo(size: 26, radius: 10),
          ),
        ),
        actions: [
          Stack(
            alignment: Alignment.center,
            children: [
              IconButton(
                tooltip: 'Notifications',
                onPressed: () => context.push('/notifications'),
                icon: const Icon(Icons.notifications_none_rounded),
              ),
              if (unread > 0)
                Positioned(
                  right: 8,
                  top: 8,
                  child: IgnorePointer(
                    child: CircleAvatar(
                      radius: 8,
                      backgroundColor: AppColors.primaryOrange,
                      child: Text(
                        unread > 99 ? '99+' : '$unread',
                        style: const TextStyle(color: Colors.white, fontSize: 9, fontWeight: FontWeight.w700),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ],
      ),
      body: _buildBody(context),
    );
  }

  Widget _buildBody(BuildContext context) {
    final university = ref.watch(selectedUniversityProvider).value;
    final name = ref.watch(currentDisplayNameProvider);
    final greeting = greetingFor(DateTime.now(), name);
    final universityId = university?.id ?? '';

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Text(greeting, style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w700)),
        const SizedBox(height: 4),
        GestureDetector(
          onTap: () => context.go('/universities'),
          child: Text(
            university == null ? 'Select your university' : university.name,
            style: TextStyle(color: Theme.of(context).colorScheme.primary),
          ),
        ),
        const SizedBox(height: 16),
        _sectionTitle(context, 'Highlights', onSeeAll: null),
        const SizedBox(height: 8),
        _bannerSection(universityId),
        const SizedBox(height: 16),
        _sectionTitle(context, 'Services', onSeeAll: () => context.go('/services')),
        const SizedBox(height: 8),
        _categorySection(),
        const SizedBox(height: 16),
        _sectionTitle(context, 'Announcements', onSeeAll: null),
        const SizedBox(height: 8),
        _announcementSection(universityId),
      ],
    );
  }

  Widget _sectionTitle(BuildContext context, String title, {VoidCallback? onSeeAll}) {
    return Row(
      children: [
        Text(title, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
        const Spacer(),
        if (onSeeAll != null)
          TextButton(onPressed: onSeeAll, child: const Text('See all')),
      ],
    );
  }

  Widget _bannerSection(String universityId) {
    final banners = ref.watch(activeBannersStreamProvider);
    return banners.when(
      loading: () => const SizedBox(height: 140, child: LoadingState()),
      error: (error, _) => ErrorState(
        message: 'Could not load banners: $error',
        onRetry: () => ref.invalidate(activeBannersStreamProvider),
      ),
      data: (all) {
        final visible = all.where((banner) => banner.visibleTo(universityId.isEmpty ? null : universityId)).toList();
        if (visible.isEmpty) {
          return GlassCard(
            child: Container(
              height: 120,
              decoration: BoxDecoration(gradient: AppColors.orangeGradient, borderRadius: BorderRadius.circular(16)),
              child: const Center(
                child: Padding(
                  padding: EdgeInsets.all(16),
                  child: Text(
                    'UniQalbi — A New Generation of Student Solutions',
                    style: TextStyle(color: Colors.white, fontWeight: FontWeight.w700),
                    textAlign: TextAlign.center,
                  ),
                ),
              ),
            ),
          );
        }
        return LayoutBuilder(
          builder: (context, constraints) {
            if (constraints.maxWidth >= 820) {
              return GridView.builder(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: 2,
                  mainAxisExtent: 150,
                  crossAxisSpacing: 12,
                  mainAxisSpacing: 12,
                ),
                itemCount: visible.length,
                itemBuilder: (_, index) => _bannerCard(context, visible[index]),
              );
            }
            return Column(
              children: [
                SizedBox(
                  height: 150,
                  child: PageView.builder(
                    controller: _bannerPageController,
                    itemCount: visible.length,
                    itemBuilder: (_, index) => Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 2),
                      child: _bannerCard(context, visible[index]),
                    ),
                  ),
                ),
                if (visible.length > 1)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        for (var i = 0; i < visible.length; i++)
                          Container(
                            width: 6,
                            height: 6,
                            margin: const EdgeInsets.symmetric(horizontal: 3),
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: i == (_bannerPageController.hasClients ? _bannerPageController.page?.round() ?? 0 : 0)
                                  ? AppColors.primaryOrange
                                  : Colors.grey.withValues(alpha: 0.4),
                            ),
                          ),
                      ],
                    ),
                  ),
              ],
            );
          },
        );
      },
    );
  }

  Widget _bannerCard(BuildContext context, BannerItem banner) {
    final route = banner.actionRoute.startsWith('/') ? banner.actionRoute : '/home';
    return GlassCard(
      padding: EdgeInsets.zero,
      child: InkWell(
        onTap: () => context.go(route),
        borderRadius: BorderRadius.circular(16),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(16),
          child: Stack(
            fit: StackFit.expand,
            children: [
              if (banner.imageUrl.isNotEmpty)
                CachedNetworkImage(
                  imageUrl: banner.imageUrl,
                  fit: BoxFit.cover,
                  placeholder: (_, __) => Container(color: Colors.grey.shade300),
                  errorWidget: (_, __, ___) => _bannerFallback(banner),
                )
              else
                _bannerFallback(banner),
              Container(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    colors: [Colors.transparent, Colors.black.withValues(alpha: 0.65)],
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.end,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(banner.title,
                        style: const TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.w700)),
                    if (banner.subtitle.isNotEmpty)
                      Text(banner.subtitle,
                          style: const TextStyle(color: Colors.white70, fontSize: 12)),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _bannerFallback(BannerItem banner) {
    return Container(
      decoration: const BoxDecoration(gradient: AppColors.orangeGradient),
      child: Center(
        child: Icon(Icons.campaign_rounded, size: 48, color: Colors.white.withValues(alpha: 0.8)),
      ),
    );
  }

  Widget _categorySection() {
    final categories = ref.watch(serviceCategoriesStreamProvider);
    return categories.when(
      loading: () => const SizedBox(height: 90, child: LoadingState()),
      error: (error, _) => ErrorState(
        message: 'Could not load service categories: $error',
        onRetry: () => ref.invalidate(serviceCategoriesStreamProvider),
      ),
      data: (items) {
        if (items.isEmpty) {
          return const EmptyState(
            title: 'No services available yet',
            subtitle: 'Services added by the admin will appear here automatically.',
            icon: Icons.apps_outlined,
          );
        }
        return LayoutBuilder(
          builder: (context, constraints) {
            final count = constraints.maxWidth >= 900 ? 6 : constraints.maxWidth >= 560 ? 4 : 3;
            return AnimatedBuilder(
              animation: _glowAnimation,
              builder: (context, _) {
                // Reduced-motion users get a steady orange border instead.
                final glow = _reduceMotion(context) ? 0.7 : _glowAnimation.value;
                return GridView.builder(
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: count,
                    crossAxisSpacing: 8,
                    mainAxisSpacing: 8,
                    childAspectRatio: 0.9,
                  ),
                  itemCount: items.length,
                  itemBuilder: (_, index) {
                    final category = items[index];
                    return _GlowingServiceBox(
                      glow: glow,
                      child: ServiceTile(
                        label: category.name,
                        icon: serviceIconFor(category.key),
                        onTap: () => context.go(serviceRouteFor(category.key)),
                      ),
                    );
                  },
                );
              },
            );
          },
        );
      },
    );
  }

  Widget _announcementSection(String universityId) {
    final announcements = ref.watch(publishedAnnouncementsStreamProvider);
    return announcements.when(
      loading: () => const SizedBox(height: 90, child: LoadingState()),
      error: (error, _) => ErrorState(
        message: 'Could not load announcements: $error',
        onRetry: () => ref.invalidate(publishedAnnouncementsStreamProvider),
      ),
      data: (items) {
        final visible = items
            .where((item) => item.visibleTo(universityId.isEmpty ? null : universityId))
            .toList();
        if (visible.isEmpty) {
          return const EmptyState(
            title: 'No announcements',
            subtitle: 'University updates will appear here.',
            icon: Icons.campaign_outlined,
          );
        }
        return Column(
          children: [
            for (final announcement in visible)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: GlassCard(
                  child: ListTile(
                    leading: const Icon(Icons.campaign, color: AppColors.primaryOrange),
                    title: Text(announcement.title, style: const TextStyle(fontWeight: FontWeight.w600)),
                    subtitle: Text(announcement.body),
                  ),
                ),
              ),
          ],
        );
      },
    );
  }
}

/// Orange border + soft glow around a service tile. [glow] is driven by a
/// repeating 1.8s controller in the parent, so all tiles pulse together.
class _GlowingServiceBox extends StatelessWidget {
  const _GlowingServiceBox({required this.glow, required this.child});

  final double glow;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: AppColors.primaryOrange.withValues(alpha: 0.35 + 0.65 * glow),
          width: 1.6,
        ),
        boxShadow: [
          BoxShadow(
            color: AppColors.primaryOrange.withValues(alpha: 0.06 + 0.16 * glow),
            blurRadius: 8 + 8 * glow,
            spreadRadius: 0.5,
          ),
        ],
      ),
      child: child,
    );
  }
}
