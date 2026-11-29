import 'package:flutter_test/flutter_test.dart';
import 'package:uniqalbi_provider_dashboard/domain/provider_policy.dart';

void main() {
  const activeProfile = <String, dynamic>{
    'status': 'active',
    'approved': true,
    'universityId': 'uni-1',
    'displayName': 'Campus Eats',
    'serviceCategoryKeys': ['food', 'jobs'],
  };
  const providerUser = <String, dynamic>{
    'role': 'provider',
    'universityId': 'uni-1',
    'displayName': 'Campus Eats',
  };
  const providerClaims = <String, dynamic>{'role': 'provider', 'universityId': 'uni-1'};

  group('evaluateProviderAccess', () {
    test('active approved provider is granted access with assigned keys', () {
      final result = evaluateProviderAccess(
        uid: 'uid-1',
        claims: providerClaims,
        userDoc: providerUser,
        providerDoc: activeProfile,
      );
      expect(result.state, ProviderAccessState.active);
      expect(result.isActive, isTrue);
      expect(result.assignedCategoryKeys, ['food', 'jobs']);
      expect(result.universityId, 'uni-1');
    });

    test('pending profile is not granted access', () {
      final result = evaluateProviderAccess(
        uid: 'uid-1',
        claims: providerClaims,
        userDoc: providerUser,
        providerDoc: const <String, dynamic>{'status': 'pending', 'approved': false, 'universityId': 'uni-1'},
      );
      expect(result.state, ProviderAccessState.pending);
      expect(result.message, contains('approval'));
    });

    test('approved=false with active status stays pending', () {
      final result = evaluateProviderAccess(
        uid: 'uid-1',
        claims: providerClaims,
        userDoc: providerUser,
        providerDoc: const <String, dynamic>{'status': 'active', 'approved': false, 'universityId': 'uni-1'},
      );
      expect(result.state, ProviderAccessState.pending);
    });

    test('suspended and disabled profiles are surfaced distinctly', () {
      for (final status in ['suspended', 'disabled']) {
        final result = evaluateProviderAccess(
          uid: 'uid-1',
          claims: providerClaims,
          userDoc: providerUser,
          providerDoc: <String, dynamic>{'status': status, 'approved': true, 'universityId': 'uni-1'},
        );
        expect(result.state, ProviderAccessState.suspended);
        expect(result.message, isNotEmpty);
      }
    });

    test('student role is unauthorized', () {
      final result = evaluateProviderAccess(
        uid: 'uid-1',
        claims: const <String, dynamic>{'role': 'student'},
        userDoc: const <String, dynamic>{'role': 'student', 'universityId': 'uni-1'},
        providerDoc: activeProfile,
      );
      expect(result.state, ProviderAccessState.unauthorized);
    });

    test('claim and Firestore role must agree', () {
      final result = evaluateProviderAccess(
        uid: 'uid-1',
        claims: const <String, dynamic>{'role': 'student', 'universityId': 'uni-1'},
        userDoc: providerUser,
        providerDoc: activeProfile,
      );
      expect(result.state, ProviderAccessState.unauthorized);
    });

    test('missing university routes to onboarding', () {
      final result = evaluateProviderAccess(
        uid: 'uid-1',
        claims: const <String, dynamic>{'role': 'provider'},
        userDoc: const <String, dynamic>{'role': 'provider'},
        providerDoc: const <String, dynamic>{'status': 'active', 'approved': true},
      );
      expect(result.state, ProviderAccessState.needsUniversity);
    });

    test('missing provider profile is pending, not active', () {
      final result = evaluateProviderAccess(
        uid: 'uid-1',
        claims: providerClaims,
        userDoc: providerUser,
        providerDoc: null,
      );
      expect(result.state, ProviderAccessState.pending);
    });

    test('signed-out state is explicit', () {
      final result = evaluateProviderAccess(uid: null, claims: null, userDoc: null, providerDoc: null);
      expect(result.state, ProviderAccessState.signedOut);
    });
  });
}
