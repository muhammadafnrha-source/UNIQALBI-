// Centralized admin authentication/authorization state.
//
// GoRouter cannot await Firestore/claims in redirect(), so this gate mirrors
// Firebase auth/token changes into a ValueNotifier that the router observes.
import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

// Exact role strings from docs/platform_contracts_v2.md. Do not trust client
// claims for authorization; the Worker re-checks every mutation.
const roleStudent = 'student';
const roleProvider = 'provider';
const roleSuperAdmin = 'super_admin';
const rolePlatformAdmin = 'platform_admin';
const roleUniversityAdmin = 'university_admin';
const roleOperationsManager = 'operations_manager';
const roleFinanceManager = 'finance_manager';
const roleContentModerator = 'content_moderator';
const roleCustomerSupportAgent = 'customer_support_agent';
/// Orders staff may only use the unified orders screen; never admin content,
/// configuration or other modules.
const roleOrdersAdmin = 'orders_admin';

const allUserRoles = <String>{
  roleStudent,
  roleProvider,
  roleSuperAdmin,
  rolePlatformAdmin,
  roleUniversityAdmin,
  roleOperationsManager,
  roleFinanceManager,
  roleContentModerator,
  roleCustomerSupportAgent,
  roleOrdersAdmin,
};

/// Roles allowed into the Admin Dashboard shell. Includes orders staff so the
/// shared gate accepts their session; route-level checks remain strict.
const adminRoles = <String>{
  roleSuperAdmin,
  rolePlatformAdmin,
  roleUniversityAdmin,
  roleOperationsManager,
  roleFinanceManager,
  roleContentModerator,
  roleCustomerSupportAgent,
  roleOrdersAdmin,
};

/// Admin roles other than orders staff (used for the shared overview page).
const dashboardAdminRoles = <String>{
  roleSuperAdmin,
  rolePlatformAdmin,
  roleUniversityAdmin,
  roleOperationsManager,
  roleFinanceManager,
  roleContentModerator,
  roleCustomerSupportAgent,
};

const superAdminRoles = <String>{roleSuperAdmin};
const ordersAdminRoles = <String>{roleOrdersAdmin};
const platformAdminRoles = <String>{roleSuperAdmin, rolePlatformAdmin};
const contentRoles = <String>{
  roleSuperAdmin,
  rolePlatformAdmin,
  roleUniversityAdmin,
  roleOperationsManager,
  roleContentModerator,
};
const operationsRoles = <String>{
  roleSuperAdmin,
  rolePlatformAdmin,
  roleUniversityAdmin,
  roleOperationsManager,
};


class AdminSession {
  final User? user;
  final String? role;
  final String? status;
  final String? universityId;
  final bool resolving;

  const AdminSession({
    this.user,
    this.role,
    this.status,
    this.universityId,
    this.resolving = false,
  });

  bool get isAuthenticated => user != null;
  bool get isAdmin =>
      user != null &&
      role != null &&
      adminRoles.contains(role) &&
      status != 'suspended' &&
      status != 'disabled';
}

class AdminNavItem {
  final String path;
  final IconData icon;
  final String label;
  final Set<String> roles;

  const AdminNavItem(this.path, this.icon, this.label, this.roles);
}

const adminNavigation = <AdminNavItem>[
  AdminNavItem('/overview', Icons.dashboard, 'Overview', dashboardAdminRoles),
  AdminNavItem('/universities', Icons.school, 'Universities', platformAdminRoles),
  AdminNavItem('/structure', Icons.account_tree, 'Campuses & Faculties', {
    roleSuperAdmin, rolePlatformAdmin, roleUniversityAdmin,
  }),
  AdminNavItem('/users', Icons.people, 'Users', {
    roleSuperAdmin, rolePlatformAdmin, roleUniversityAdmin,
  }),
  AdminNavItem('/providers', Icons.badge, 'Providers', {
    roleSuperAdmin, rolePlatformAdmin, roleUniversityAdmin,
  }),
  AdminNavItem('/services', Icons.apps, 'Services', platformAdminRoles),
  AdminNavItem('/listings', Icons.storefront, 'Listings Review', contentRoles),
  AdminNavItem('/banners', Icons.view_carousel, 'Banners', contentRoles),
  AdminNavItem('/announcements', Icons.campaign, 'Announcements', contentRoles),
  AdminNavItem('/food/orders', Icons.receipt_long, 'Orders', {
    roleSuperAdmin,
    rolePlatformAdmin,
    roleUniversityAdmin,
    roleOperationsManager,
    roleFinanceManager,
    roleOrdersAdmin,
  }),
  AdminNavItem('/orders-admins', Icons.people_alt_outlined, 'Orders Admins', superAdminRoles),
  AdminNavItem('/pricing', Icons.local_offer, 'Pricing & Coupons', {
    roleSuperAdmin, rolePlatformAdmin, roleFinanceManager,
  }),
  AdminNavItem('/moderation', Icons.gavel, 'Moderation', contentRoles),
  AdminNavItem('/notifications', Icons.notifications, 'Notifications', {
    roleSuperAdmin, rolePlatformAdmin, roleUniversityAdmin, roleOperationsManager, roleCustomerSupportAgent,
  }),
  AdminNavItem('/uniqsnap', Icons.camera_alt, 'UniqSnap', {
    roleSuperAdmin, rolePlatformAdmin, roleOperationsManager, roleContentModerator,
  }),
  AdminNavItem('/storage', Icons.storage, 'Storage', operationsRoles),
  AdminNavItem('/audit', Icons.history, 'Audit Logs', platformAdminRoles),
  AdminNavItem('/roles', Icons.admin_panel_settings, 'Roles & Permissions', superAdminRoles),
  AdminNavItem('/settings', Icons.settings, 'Settings', platformAdminRoles),
  AdminNavItem('/analytics', Icons.bar_chart, 'Analytics', {
    roleSuperAdmin, rolePlatformAdmin, roleOperationsManager, roleFinanceManager,
  }),
];

List<AdminNavItem> navigationFor(String? role) =>
    role == null ? const [] : adminNavigation.where((n) => n.roles.contains(role)).toList();

/// Orders staff land directly on their only permitted screen. Everyone else
/// starts at the dashboard; keeping this in one place prevents login/router
/// redirect loops for scoped roles.
String landingFor(String? role) =>
    role == roleOrdersAdmin ? '/food/orders' : '/overview';

bool canAccessRoute(String? role, String location) {
  if (role == null || !adminRoles.contains(role)) return false;
  final path = location.split('?').first;
  const publicPaths = <String>{'/unauthorized', '/checking', '/login'};
  if (publicPaths.contains(path)) return true;
  // Orders staff are intentionally restricted to the unified orders screen.
  if (role == roleOrdersAdmin) return path == '/food/orders';
  for (final item in adminNavigation) {
    if (path == item.path || path.startsWith('${item.path}/')) {
      return item.roles.contains(role);
    }
  }
  return false;
}

/// Privileged roles may only be assigned by a super admin. The backend repeats
/// this check; the UI hides the control to avoid confusing rejected requests.
bool canAssignRole(String? actorRole, String targetRole) {
  if (actorRole == null || !adminRoles.contains(actorRole)) return false;
  if (!adminRoles.contains(targetRole)) return true;
  return actorRole == roleSuperAdmin;
}

/// Privileged roles are the university-scoped admin roles. Orders staff are
/// deliberately not privileged even though the gate admits them.
bool isPrivilegedRole(String role) => dashboardAdminRoles.contains(role);


class AdminAuthGate extends ChangeNotifier {
  AdminSession _session;

  AdminAuthGate() : _session = const AdminSession(resolving: true) {
    _authSubscription = FirebaseAuth.instance.authStateChanges().listen((_) => refresh());
    // Claims can be refreshed/changed without authStateChanges firing (for
    // example after an admin grants a new role). idTokenChanges covers that.
    _tokenSubscription = FirebaseAuth.instance.idTokenChanges().listen((_) => refresh());
    refresh();
  }

  /// Test seam: seeds a session without touching Firebase plugins. The router
  /// can then be pumped with a deterministic signed-out/admin session.
  AdminAuthGate.withSession(AdminSession session) : _session = session;

  AdminSession get session => _session;

  void _setSession(AdminSession next) {
    _session = next;
    notifyListeners();
  }

  StreamSubscription<User?>? _authSubscription;
  StreamSubscription<User?>? _tokenSubscription;
  int _generation = 0;

  Future<void> refresh() async {
    final generation = ++_generation;
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) {
      _setSession(const AdminSession());
      return;
    }
    _setSession(AdminSession(user: user, resolving: true));
    try {
      final token = await user.getIdTokenResult();
      final claims = token.claims ?? const <String, dynamic>{};
      // Token claims are authoritative; the user document is only a fallback
      // for accounts whose claims have not been provisioned yet.
      String? role = claims['role'] as String?;
      String? status = claims['status'] as String?;
      String? universityId = (claims['universityId'] as String?)?.trim();
      if (universityId?.isEmpty ?? true) universityId = null;
      try {
        final doc = await FirebaseFirestore.instance
            .collection('users')
            .doc(user.uid)
            .get(const GetOptions(source: Source.serverAndCache));
        final data = doc.data();
        if (data != null) {
          role ??= data['role'] as String?;
          status ??= data['status'] as String?;
          universityId ??= data['universityId'] as String?;
        }
      } catch (_) {
        // Token claims are the fallback if the user document is unavailable.
      }
      if (generation != _generation) return;
      _setSession(AdminSession(
        user: user,
        role: role,
        status: status,
        universityId: universityId,
      ));
    } catch (_) {
      if (generation != _generation) return;
      _setSession(AdminSession(user: user, role: null));
    }
  }

  Future<void> signOut() => FirebaseAuth.instance.signOut();

  void dispose() {
    _authSubscription?.cancel();
    _tokenSubscription?.cancel();
    super.dispose();
  }
}

final adminAuthGateProvider = ChangeNotifierProvider<AdminAuthGate>((ref) {
  return AdminAuthGate();
});
