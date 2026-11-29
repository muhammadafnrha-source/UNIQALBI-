// Centralized admin authentication/authorization state.
//
// GoRouter cannot await Firestore/claims in redirect(), so this gate mirrors
// Firebase auth/token changes into a ValueNotifier that the router observes.
import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

const adminRoles = <String>{
  'super_admin',
  'platform_admin',
  'university_admin',
  'operations_manager',
  'finance_manager',
  'content_moderator',
  'customer_support_agent',
};

const superAdminRoles = <String>{'super_admin'};
const platformAdminRoles = <String>{'super_admin', 'platform_admin'};

class AdminSession {
  final User? user;
  final String? role;
  final String? status;
  final bool resolving;

  const AdminSession({this.user, this.role, this.status, this.resolving = false});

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
  AdminNavItem('/overview', Icons.dashboard, 'Overview', adminRoles),
  AdminNavItem('/universities', Icons.school, 'Universities', platformAdminRoles),
  AdminNavItem('/structure', Icons.account_tree, 'Campuses & Faculties', {
    'super_admin', 'platform_admin', 'university_admin',
  }),
  AdminNavItem('/users', Icons.people, 'Users', {
    'super_admin', 'platform_admin', 'university_admin',
  }),
  AdminNavItem('/services', Icons.apps, 'Services', platformAdminRoles),
  AdminNavItem('/food/orders', Icons.receipt_long, 'Food Orders', {
    'super_admin', 'platform_admin', 'university_admin', 'operations_manager', 'finance_manager',
  }),
  AdminNavItem('/pricing', Icons.local_offer, 'Pricing & Coupons', {
    'super_admin', 'platform_admin', 'finance_manager',
  }),
  AdminNavItem('/moderation', Icons.gavel, 'Moderation', {
    'super_admin', 'platform_admin', 'university_admin', 'content_moderator',
  }),
  AdminNavItem('/notifications', Icons.notifications, 'Notifications', {
    'super_admin', 'platform_admin', 'university_admin', 'operations_manager', 'customer_support_agent',
  }),
  AdminNavItem('/uniqsnap', Icons.camera_alt, 'UniqSnap', {
    'super_admin', 'platform_admin', 'operations_manager',
  }),
  AdminNavItem('/storage', Icons.storage, 'Storage', {
    'super_admin', 'platform_admin', 'operations_manager',
  }),
  AdminNavItem('/audit', Icons.history, 'Audit Logs', platformAdminRoles),
  AdminNavItem('/analytics', Icons.bar_chart, 'Analytics', {
    'super_admin', 'platform_admin', 'operations_manager', 'finance_manager',
  }),
];

List<AdminNavItem> navigationFor(String? role) =>
    role == null ? const [] : adminNavigation.where((n) => n.roles.contains(role)).toList();

bool canAccessRoute(String? role, String location) {
  if (role == null || !adminRoles.contains(role)) return false;
  if (location == '/unauthorized' || location == '/checking') return true;
  return adminNavigation.any((n) => n.path == location && n.roles.contains(role));
}

class AdminAuthGate extends ChangeNotifier {
  AdminSession _session = const AdminSession(resolving: true);
  AdminSession get session => _session;

  void _setSession(AdminSession next) {
    _session = next;
    notifyListeners();
  }

  StreamSubscription<User?>? _authSubscription;
  StreamSubscription<User?>? _tokenSubscription;
  int _generation = 0;

  AdminAuthGate() {
    _authSubscription = FirebaseAuth.instance.authStateChanges().listen((_) => refresh());
    // Claims can be refreshed/changed without authStateChanges firing (for
    // example after an admin grants a new role). idTokenChanges covers that.
    _tokenSubscription = FirebaseAuth.instance.idTokenChanges().listen((_) => refresh());
    refresh();
  }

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
      String? role = claims['role'] as String?;
      String? status;
      try {
        final doc = await FirebaseFirestore.instance
            .collection('users')
            .doc(user.uid)
            .get(const GetOptions(source: Source.serverAndCache));
        final data = doc.data();
        if (data != null) {
          role = data['role'] as String? ?? role;
          status = data['status'] as String?;
        }
      } catch (_) {
        // Token claims are the fallback if the user document is unavailable.
      }
      if (generation != _generation) return;
      _setSession(AdminSession(user: user, role: role, status: status));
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
