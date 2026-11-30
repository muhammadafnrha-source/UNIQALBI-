// Provider dashboard entry point: Firebase Auth + strict provider gate.
import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:uniqalbi_design_system/design_system.dart';

import 'api/worker_api_client.dart';
import 'domain/provider_policy.dart';
import 'ui/auth_screens.dart';
import 'ui/provider_shell.dart';

export 'ui/auth_screens.dart' show ProviderLoginScreen;

class ProviderDashboard extends StatefulWidget {
  const ProviderDashboard({
    super.key,
    this.apiClient,
    this.themeMode = ThemeMode.system,
    this.onThemeModeChanged,
  });

  /// Injectable for tests; production uses the Worker API with Firebase tokens.
  final WorkerApiClient? apiClient;
  final ThemeMode themeMode;
  final ValueChanged<ThemeMode>? onThemeModeChanged;

  @override
  State<ProviderDashboard> createState() => _ProviderDashboardState();
}

class _ProviderDashboardState extends State<ProviderDashboard> {
  late final WorkerApiClient _api;
  StreamSubscription<User?>? _authSubscription;
  StreamSubscription<DocumentSnapshot<Map<String, dynamic>>>? _userDocSubscription;
  StreamSubscription<DocumentSnapshot<Map<String, dynamic>>>? _profileDocSubscription;
  User? _user;
  Map<String, dynamic>? _claims;
  String? _claimsError;
  bool _checkingClaims = false;
  int _tokenRevision = 0;

  // Both Firestore documents are watched in parallel: neither snapshot blocks
  // the other, and live profile changes still update the gate immediately.
  DocumentSnapshot<Map<String, dynamic>>? _userSnapshot;
  DocumentSnapshot<Map<String, dynamic>>? _profileSnapshot;
  Object? _userDocError;
  Object? _profileDocError;
  bool _userDocReady = false;
  bool _profileDocReady = false;

  @override
  void initState() {
    super.initState();
    _api = widget.apiClient ?? WorkerApiClient();
    _authSubscription = FirebaseAuth.instance.authStateChanges().listen((user) {
      if (!mounted) return;
      _user = user;
      _claims = null;
      _claimsError = null;
      _cancelDocReads();
      if (user == null) {
        setState(() {});
        return;
      }
      _watchProfileDocs(user);
      _loadClaims(user);
    });
  }

  void _cancelDocReads() {
    _userDocSubscription?.cancel();
    _profileDocSubscription?.cancel();
    _userDocSubscription = null;
    _profileDocSubscription = null;
    _userSnapshot = null;
    _profileSnapshot = null;
    _userDocError = null;
    _profileDocError = null;
    _userDocReady = false;
    _profileDocReady = false;
  }

  void _watchProfileDocs(User user) {
    final firestore = FirebaseFirestore.instance;
    _userDocSubscription = firestore.collection('users').doc(user.uid).snapshots().listen(
      (snapshot) {
        if (!mounted) return;
        setState(() {
          _userSnapshot = snapshot;
          _userDocError = null;
          _userDocReady = true;
        });
      },
      onError: (Object error) {
        if (!mounted) return;
        setState(() => _userDocError = error);
      },
    );
    _profileDocSubscription = firestore.collection('provider_profiles').doc(user.uid).snapshots().listen(
      (snapshot) {
        if (!mounted) return;
        setState(() {
          _profileSnapshot = snapshot;
          _profileDocError = null;
          _profileDocReady = true;
        });
      },
      onError: (Object error) {
        if (!mounted) return;
        setState(() => _profileDocError = error);
      },
    );
  }

  @override
  void dispose() {
    _authSubscription?.cancel();
    _userDocSubscription?.cancel();
    _profileDocSubscription?.cancel();
    super.dispose();
  }

  Future<void> _loadClaims(User user) async {
    final revision = ++_tokenRevision;
    setState(() {
      _claims = null;
      _claimsError = null;
      _checkingClaims = true;
    });
    try {
      // Cached token on cold start: a forced refresh adds a network round trip
      // before the first meaningful frame. Claims are refreshed explicitly via
      // _refreshClaims() after onboarding or admin approval.
      final result = await user.getIdTokenResult();
      if (!mounted || revision != _tokenRevision || _user?.uid != user.uid) return;
      setState(() {
        _claims = (result.claims ?? <dynamic, dynamic>{})
            .map((key, value) => MapEntry<String, dynamic>('$key', value));
        _checkingClaims = false;
      });
    } catch (error) {
      if (!mounted || revision != _tokenRevision) return;
      setState(() {
        _claimsError = 'Could not verify your sign-in: $error';
        _checkingClaims = false;
      });
    }
  }

  Future<void> _signOut() async {
    await FirebaseAuth.instance.signOut();
    if (mounted) setState(() => _user = null);
  }

  void _refreshClaims() {
    final user = _user;
    if (user != null) _loadClaims(user);
  }

  void _retryDocs() {
    final user = _user;
    if (user == null) return;
    _cancelDocReads();
    setState(() {});
    _watchProfileDocs(user);
  }

  Widget _loadingScreen() => const BrandedStartupScreen(message: 'Checking provider access…');

  Widget _messageScreen(ProviderGateResult result, {List<Widget> actions = const <Widget>[]}) {
    return ProviderMessageScreen(
      icon: switch (result.state) {
        ProviderAccessState.pending => Icons.hourglass_top,
        ProviderAccessState.suspended => Icons.lock_outline,
        _ => Icons.no_accounts,
      },
      title: switch (result.state) {
        ProviderAccessState.pending => 'Approval pending',
        ProviderAccessState.suspended => 'Account suspended',
        _ => 'Access denied',
      },
      message: result.message,
      onSignOut: _signOut,
      actions: actions,
    );
  }

  Widget _gateScreen(ProviderGateResult result, Map<String, dynamic>? userDoc) {
    switch (result.state) {
      case ProviderAccessState.signedOut:
        return ProviderLoginScreen();
      case ProviderAccessState.checking:
        return _loadingScreen();
      case ProviderAccessState.pending:
      case ProviderAccessState.suspended:
      case ProviderAccessState.unauthorized:
        return _messageScreen(result);
      case ProviderAccessState.needsUniversity:
        return ProviderUniversityOnboardingScreen(
          api: _api,
          initialDisplayName: (userDoc?['displayName'] as String?) ?? result.displayName ?? '',
          initialPhone: (userDoc?['phone'] as String?) ?? '',
          onUpdated: _refreshClaims,
          onSignOut: _signOut,
        );
      case ProviderAccessState.active:
        return ProviderShell(
          api: _api,
          uid: _user!.uid,
          gate: result,
          themeMode: widget.themeMode,
          onThemeModeChanged: widget.onThemeModeChanged,
          onSignOut: _signOut,
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    final user = _user;
    if (user == null) return ProviderLoginScreen();
    if (_checkingClaims || _claims == null) return _loadingScreen();
    if (_claimsError != null) {
      return ProviderMessageScreen(
        icon: Icons.wifi_off,
        title: 'Unable to verify access',
        message: _claimsError!,
        onSignOut: _signOut,
        actions: [
          ElevatedButton(onPressed: _refreshClaims, child: const Text('Retry')),
        ],
      );
    }

    final docError = _userDocError ?? _profileDocError;
    if (docError != null) {
      return ProviderMessageScreen(
        icon: Icons.error_outline,
        title: 'Account unavailable',
        message: 'Could not read your account: $docError',
        onSignOut: _signOut,
        actions: [ElevatedButton(onPressed: _retryDocs, child: const Text('Retry'))],
      );
    }
    if (!_userDocReady || !_profileDocReady) return _loadingScreen();

    final userDoc = _userSnapshot?.exists == true ? _userSnapshot!.data() : null;
    final providerDoc = _profileSnapshot?.exists == true ? _profileSnapshot!.data() : null;
    final result = evaluateProviderAccess(
      uid: user.uid,
      claims: _claims,
      userDoc: userDoc,
      providerDoc: providerDoc,
    );
    return _gateScreen(result, userDoc);
  }
}
