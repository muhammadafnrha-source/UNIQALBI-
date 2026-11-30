import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:uniqalbi_design_system/design_system.dart';
import 'shell.dart';
import 'services/admin_auth.dart';
import 'pages/overview_page.dart';
import 'pages/universities_page.dart';
import 'pages/university_structure_page.dart';
import 'pages/users_page.dart';
import 'pages/services_page.dart';
import 'pages/listings_page.dart';
import 'pages/providers_page.dart';
import 'pages/orders_admins_page.dart';
import 'pages/banners_page.dart';
import 'pages/announcements_page.dart';
import 'pages/food_orders_page.dart';
import 'pages/pricing_page.dart';
import 'pages/settings_page.dart';
import 'pages/roles_page.dart';
import 'pages/moderation_page.dart';
import 'pages/notifications_page.dart';
import 'pages/uniqsnap_page.dart';
import 'pages/storage_page.dart';
import 'pages/audit_logs_page.dart';
import 'pages/analytics_page.dart';
import 'pages/login_page.dart';
import 'pages/checking_page.dart';
import 'pages/unauthorized_page.dart';

final adminRouterProvider = Provider<GoRouter>((ref) {
  final gate = ref.read(adminAuthGateProvider);

  return GoRouter(
    initialLocation: '/overview',
    // Firebase auth/token changes and role resolution happen without a widget
    // rebuild. The gate notifies GoRouter so redirect re-runs immediately.
    refreshListenable: gate,
    redirect: (context, state) {
      final session = gate.session;
      final location = state.matchedLocation;
      final isLogin = location == '/login';
      final isChecking = location == '/checking';
      final isUnauthorized = location == '/unauthorized';

      if (!session.isAuthenticated) {
        if (session.resolving && !isLogin) return '/checking';
        return isLogin ? null : '/login';
      }

      if (session.resolving) return isChecking ? null : '/checking';

      if (isLogin || isChecking) {
        return session.isAdmin ? landingFor(session.role) : '/unauthorized';
      }

      if (!session.isAdmin) return isUnauthorized ? null : '/unauthorized';
      if (isUnauthorized) return landingFor(session.role);
      if (!canAccessRoute(session.role, location)) return '/unauthorized';
      return null;
    },
    routes: [
      GoRoute(path: '/login', builder: (_, __) => const AdminLoginPage()),
      GoRoute(path: '/checking', builder: (_, __) => const AdminCheckingPage()),
      GoRoute(path: '/unauthorized', builder: (_, __) => const AdminUnauthorizedPage()),
      ShellRoute(
        builder: (_, state, child) => AdminShell(child: child),
        routes: [
          GoRoute(path: '/overview', builder: (_, __) => const OverviewPage()),
          GoRoute(path: '/universities', builder: (_, __) => const UniversitiesPage()),
          GoRoute(path: '/structure', builder: (_, __) => const UniversityStructurePage()),
          GoRoute(path: '/users', builder: (_, __) => const UsersPage()),
          GoRoute(path: '/providers', builder: (_, __) => const ProvidersPage()),
          GoRoute(path: '/services', builder: (_, __) => const ServicesPage()),
          GoRoute(path: '/listings', builder: (_, __) => const ListingsPage()),
          GoRoute(path: '/banners', builder: (_, __) => const BannersPage()),
          GoRoute(path: '/announcements', builder: (_, __) => const AnnouncementsPage()),
          GoRoute(path: '/food/orders', builder: (_, __) => const FoodOrdersPage()),
          GoRoute(path: '/orders-admins', builder: (_, __) => const OrdersAdminsPage()),
          GoRoute(path: '/pricing', builder: (_, __) => const PricingPage()),
          GoRoute(path: '/settings', builder: (_, __) => const SettingsPage()),
          GoRoute(path: '/roles', builder: (_, __) => const RolesPage()),
          GoRoute(path: '/moderation', builder: (_, __) => const ModerationPage()),
          GoRoute(path: '/notifications', builder: (_, __) => const NotificationsPage()),
          GoRoute(path: '/uniqsnap', builder: (_, __) => const UniqSnapPage()),
          GoRoute(path: '/storage', builder: (_, __) => const StoragePage()),
          GoRoute(path: '/audit', builder: (_, __) => const AuditLogsPage()),
          GoRoute(path: '/analytics', builder: (_, __) => const AnalyticsPage()),
        ],
      ),
    ],
    errorBuilder: (context, state) => Scaffold(
      appBar: const GlassAppBar(title: 'Page unavailable'),
      body: ErrorState(
        message: 'This page could not be opened: ${state.uri}',
        onRetry: () => context.go('/overview'),
      ),
    ),
  );
});
