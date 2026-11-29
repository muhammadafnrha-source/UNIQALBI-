// apps/student_app/lib/router/app_router.dart
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:uniqalbi_design_system/design_system.dart';
import '../features/splash/splash_screen.dart';
import '../features/auth/login_screen.dart';
import '../features/auth/register_screen.dart';
import '../features/university/university_selection_screen.dart';
import '../features/home/home_screen.dart';
import '../features/services/services_screen.dart';
import '../features/notifications/notifications_screen.dart';
import '../features/food/food_list_screen.dart';
import '../features/food/food_detail_screen.dart';
import '../features/food/cart_screen.dart';
import '../features/food/orders_screen.dart';
import '../features/transport/transport_screen.dart';
import '../features/accommodation/accommodation_screen.dart';
import '../features/healthcare/healthcare_screen.dart';
import '../features/jobs/jobs_screen.dart';
import '../features/community/community_feed_screen.dart';
import '../features/uniqsnap/uniqsnap_camera_screen.dart';
import '../features/uniqsnap/uniqsnap_inbox_screen.dart';
import '../features/profile/profile_screen.dart';
import '../features/coming_soon/coming_soon_screen.dart';

GoRouter buildRouter(Ref ref) {
  return GoRouter(
    initialLocation: '/splash',
    routes: [
      GoRoute(path: '/splash', builder: (_, __) => const SplashScreen()),
      GoRoute(path: '/login', builder: (_, __) => const LoginScreen()),
      GoRoute(path: '/register', builder: (_, __) => const RegisterScreen()),
      GoRoute(path: '/universities', builder: (_, __) => const UniversitySelectionScreen()),
      GoRoute(path: '/home', builder: (_, __) => const HomeScreen()),
      GoRoute(path: '/services', builder: (_, __) => const ServicesScreen()),
      GoRoute(path: '/notifications', builder: (_, __) => const NotificationsScreen()),
      GoRoute(path: '/food', builder: (_, __) => const FoodListScreen()),
      GoRoute(path: '/food/:id', builder: (_, s) => FoodDetailScreen(id: s.pathParameters['id']!)),
      GoRoute(path: '/cart', builder: (_, __) => const CartScreen()),
      GoRoute(path: '/orders', builder: (_, __) => const OrdersScreen()),
      GoRoute(path: '/transport', builder: (_, __) => const TransportScreen()),
      GoRoute(path: '/accommodation', builder: (_, __) => const AccommodationScreen()),
      GoRoute(path: '/healthcare', builder: (_, __) => const HealthcareScreen()),
      GoRoute(path: '/jobs', builder: (_, __) => const JobsScreen()),
      GoRoute(path: '/community', builder: (_, __) => const CommunityFeedScreen()),
      GoRoute(path: '/uniqsnap/camera', builder: (_, __) => const UniqSnapCameraScreen()),
      GoRoute(path: '/uniqsnap/inbox', builder: (_, __) => const UniqSnapInboxScreen()),
      GoRoute(path: '/profile', builder: (_, __) => const ProfileScreen()),
      GoRoute(path: '/coming-soon/:key', builder: (_, s) => ComingSoonScreen(serviceKey: s.pathParameters['key']!)),
    ],
    errorBuilder: (context, state) {
      final detail = state.error == null ? '' : ' ${state.error}';
      return Scaffold(
        appBar: const GlassAppBar(title: 'Page unavailable'),
        body: ErrorState(
          message: 'This page could not be opened: ${state.uri}$detail',
          onRetry: () => context.go('/splash'),
        ),
      );
    },
  );
}
