// apps/student_app/lib/features/home/home_screen.dart
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:uniqalbi_design_system/design_system.dart';
import '../university/university_providers.dart';

class HomeScreen extends ConsumerStatefulWidget {
  const HomeScreen({super.key});
  @override
  ConsumerState<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends ConsumerState<HomeScreen> {
  int _index = 0;

  final _items = const [
    GlassNavItem(Icons.home_rounded, 'Home'),
    GlassNavItem(Icons.grid_view_rounded, 'Services'),
    GlassNavItem(Icons.camera_alt_rounded, 'UniqSnap'),
    GlassNavItem(Icons.forum_rounded, 'Community'),
    GlassNavItem(Icons.person_rounded, 'Profile'),
  ];

  @override
  Widget build(BuildContext context) {
    return AdaptiveScaffold(
      currentIndex: _index,
      onNavTap: (i) {
        setState(() => _index = i);
        switch (i) {
          case 0: context.go('/home'); break;
          case 1: context.go('/food'); break;
          case 2: context.go('/uniqsnap/camera'); break;
          case 3: context.go('/community'); break;
          case 4: context.go('/profile'); break;
        }
      },
      navItems: _items,
      appBar: const GlassAppBar(title: 'UniQalbi'),
      body: _buildBody(context),
    );
  }

  Widget _buildBody(BuildContext context) {
    final university = ref.watch(selectedUniversityProvider).value;
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        const Text('Good morning, Student', style: TextStyle(fontSize: 22, fontWeight: FontWeight.w700)),
        const SizedBox(height: 4),
        GestureDetector(
          onTap: () => context.go('/universities'),
          child: Text(
            university == null ? 'Select your university' : university.name,
            style: const TextStyle(color: Colors.grey),
          ),
        ),
        const SizedBox(height: 16),
        // Promotional banner
        GlassCard(
          child: Container(
            height: 140,
            decoration: BoxDecoration(
              gradient: AppColors.orangeGradient,
              borderRadius: BorderRadius.circular(16),
            ),
            child: const Center(child: Text('UniQalbi — A New Generation of Student Solutions', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w700), textAlign: TextAlign.center)),
          ),
        ),
        const SizedBox(height: 16),
        const Text('Services', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
        const SizedBox(height: 8),
        GridView.count(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          crossAxisCount: 4,
          children: [
            _serviceTile(context, 'Food', Icons.restaurant, '/food'),
            _serviceTile(context, 'Transport', Icons.directions_bus, '/transport'),
            _serviceTile(context, 'Housing', Icons.home, '/accommodation'),
            _serviceTile(context, 'Health', Icons.local_hospital, '/healthcare'),
            _serviceTile(context, 'Jobs', Icons.work, '/jobs'),
            _serviceTile(context, 'Community', Icons.forum, '/community'),
            _serviceTile(context, 'UniqSnap', Icons.camera_alt, '/uniqsnap/camera'),
            _serviceTile(context, 'Kalbi AI', Icons.auto_awesome, '/coming-soon/kalbi_ai'),
          ],
        ),
        const SizedBox(height: 16),
        const Text('Announcements', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
        const SizedBox(height: 8),
        const GlassCard(child: ListTile(
          leading: Icon(Icons.campaign, color: AppColors.primaryOrange),
          title: Text('Welcome to UniQalbi!'),
          subtitle: Text('Explore food, transport, accommodation and more.'),
        )),
      ],
    );
  }

  Widget _serviceTile(BuildContext context, String label, IconData icon, String route) {
    return InkWell(
      onTap: () => context.go(route),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 56, height: 56,
            decoration: BoxDecoration(
              color: AppColors.primaryOrange.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(16),
            ),
            child: Icon(icon, color: AppColors.primaryOrange),
          ),
          const SizedBox(height: 6),
          Text(label, style: const TextStyle(fontSize: 12)),
        ],
      ),
    );
  }
}
