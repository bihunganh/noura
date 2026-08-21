import 'dart:async';

import 'package:noura/features/auth/domain/auth_models.dart';
import 'package:noura/features/auth/domain/authentication_gateway.dart';
import 'package:noura/features/onboarding/domain/onboarding_persistence_gateway.dart';
import 'package:noura/features/onboarding/domain/onboarding_profile.dart';

class FakeAuthenticationGateway implements AuthenticationGateway {
  FakeAuthenticationGateway({
    this.session,
    this.onboardingComplete = false,
    this.signUpOutcome = const SignUpOutcome(requiresConfirmation: true),
  });

  AuthUserSession? session;
  bool onboardingComplete;
  SignUpOutcome signUpOutcome;
  Object? nextError;
  int signUpCalls = 0;
  int verifyCalls = 0;
  int resendCalls = 0;
  int signInCalls = 0;
  int signOutCalls = 0;
  final _changes = StreamController<AuthUserSession?>.broadcast();
  final List<Completer<bool>> _onboardingLookups = [];

  @override
  AuthUserSession? get currentSession => session;
  @override
  Stream<AuthUserSession?> get sessionChanges => _changes.stream;

  void emit(AuthUserSession? value) {
    session = value;
    _changes.add(value);
  }

  void emitError(Object error, [StackTrace? stackTrace]) {
    _changes.addError(error, stackTrace);
  }

  Completer<bool> delayNextOnboardingLookup() {
    final completer = Completer<bool>();
    _onboardingLookups.add(completer);
    return completer;
  }

  Object? _takeError() {
    final error = nextError;
    nextError = null;
    return error;
  }

  @override
  Future<SignUpOutcome> signUp({
    required String email,
    required String password,
  }) async {
    signUpCalls++;
    final error = _takeError();
    if (error != null) throw error;
    return signUpOutcome;
  }

  @override
  Future<AuthUserSession> verifySignupOtp({
    required String email,
    required String token,
  }) async {
    verifyCalls++;
    final error = _takeError();
    if (error != null) throw error;
    return session = const AuthUserSession(userId: 'user-1');
  }

  @override
  Future<void> resendSignupOtp({required String email}) async {
    resendCalls++;
    final error = _takeError();
    if (error != null) throw error;
  }

  @override
  Future<AuthUserSession> signIn({
    required String email,
    required String password,
  }) async {
    signInCalls++;
    final error = _takeError();
    if (error != null) throw error;
    return session = const AuthUserSession(userId: 'user-1');
  }

  @override
  Future<bool> hasCompletedOnboarding() async {
    final error = _takeError();
    if (error != null) throw error;
    if (_onboardingLookups.isNotEmpty) {
      return _onboardingLookups.removeAt(0).future;
    }
    return onboardingComplete;
  }

  @override
  Future<void> signOut() async {
    signOutCalls++;
    final error = _takeError();
    if (error != null) throw error;
    session = null;
    _changes.add(null);
  }

  Future<void> dispose() => _changes.close();
}

class FakeOnboardingPersistenceGateway implements OnboardingPersistenceGateway {
  int calls = 0;
  OnboardingProfile? payload;
  Object? nextError;

  @override
  Future<void> completeOnboarding(OnboardingProfile profile) async {
    calls++;
    payload = profile;
    final error = nextError;
    nextError = null;
    if (error != null) throw error;
  }
}
