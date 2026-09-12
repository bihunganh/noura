import 'dart:async';

import 'package:noura/features/auth/domain/auth_models.dart';
import 'package:noura/features/auth/domain/authentication_gateway.dart';
import 'package:noura/features/onboarding/domain/onboarding_persistence_gateway.dart';
import 'package:noura/features/onboarding/domain/onboarding_profile.dart';
import 'package:noura/features/profile/domain/profile_gateway.dart';

class FakeAuthenticationGateway implements AuthenticationGateway {
  FakeAuthenticationGateway({
    this.session,
    this.onboardingComplete = false,
    this.profileStatus,
    this.signUpOutcome = const SignUpOutcome(requiresConfirmation: true),
  });

  AuthUserSession? session;
  bool onboardingComplete;
  OnboardingProfileStatus? profileStatus;
  String? nickname = 'Noura user';
  SignUpOutcome signUpOutcome;
  Object? nextError;
  Object? nextSynchronousSignInError;
  Completer<SignUpOutcome>? nextSignUpCompletion;
  Completer<AuthUserSession>? nextSignInCompletion;
  Completer<AuthUserSession>? nextVerifyCompletion;
  Completer<void>? nextResendCompletion;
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

  Completer<AuthUserSession> delayNextSignIn() =>
      nextSignInCompletion = Completer<AuthUserSession>();

  Completer<SignUpOutcome> delayNextSignUp() =>
      nextSignUpCompletion = Completer<SignUpOutcome>();

  Completer<AuthUserSession> delayNextVerify() =>
      nextVerifyCompletion = Completer<AuthUserSession>();

  Completer<void> delayNextResend() => nextResendCompletion = Completer<void>();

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
    final completion = nextSignUpCompletion;
    nextSignUpCompletion = null;
    if (completion != null) return completion.future;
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
    final completion = nextVerifyCompletion;
    nextVerifyCompletion = null;
    if (completion != null) return completion.future;
    final error = _takeError();
    if (error != null) throw error;
    return session = const AuthUserSession(userId: 'user-1');
  }

  @override
  Future<void> resendSignupOtp({required String email}) async {
    resendCalls++;
    final completion = nextResendCompletion;
    nextResendCompletion = null;
    if (completion != null) await completion.future;
    final error = _takeError();
    if (error != null) throw error;
  }

  @override
  Future<AuthUserSession> signIn({
    required String email,
    required String password,
  }) {
    signInCalls++;
    final synchronousError = nextSynchronousSignInError;
    nextSynchronousSignInError = null;
    if (synchronousError != null) throw synchronousError;
    final completion = nextSignInCompletion;
    nextSignInCompletion = null;
    if (completion != null) return completion.future;
    final error = _takeError();
    if (error != null) return Future<AuthUserSession>.error(error);
    session = const AuthUserSession(userId: 'user-1');
    return Future<AuthUserSession>.value(session);
  }

  @override
  Future<ProfileAccessState> getProfileAccessState() async {
    final error = _takeError();
    if (error != null) throw error;
    if (_onboardingLookups.isNotEmpty) {
      final status = (await _onboardingLookups.removeAt(0).future)
          ? OnboardingProfileStatus.complete
          : OnboardingProfileStatus.incomplete;
      return ProfileAccessState(status: status, nickname: nickname);
    }
    final status =
        profileStatus ??
        (onboardingComplete
            ? OnboardingProfileStatus.complete
            : OnboardingProfileStatus.incomplete);
    return ProfileAccessState(
      status: status,
      nickname:
          status == OnboardingProfileStatus.missing ||
              status == OnboardingProfileStatus.nicknameRequired
          ? null
          : nickname,
    );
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

class FakeProfileGateway implements ProfileGateway {
  int calls = 0;
  String? submittedNickname;
  Object? nextError;
  Completer<String>? nextCompletion;

  Completer<String> delayNextCompletion() =>
      nextCompletion = Completer<String>();

  @override
  Future<String> updateNickname(String nickname) async {
    calls++;
    submittedNickname = nickname;
    final completion = nextCompletion;
    nextCompletion = null;
    if (completion != null) return completion.future;
    final error = nextError;
    nextError = null;
    if (error != null) throw error;
    return nickname.trim();
  }
}

class FakeOnboardingPersistenceGateway implements OnboardingPersistenceGateway {
  int calls = 0;
  OnboardingProfile? payload;
  Object? nextError;
  Completer<void>? nextCompletion;

  Completer<void> delayNextCompletion() => nextCompletion = Completer<void>();

  @override
  Future<void> completeOnboarding(OnboardingProfile profile) async {
    calls++;
    payload = profile;
    final completion = nextCompletion;
    nextCompletion = null;
    if (completion != null) await completion.future;
    final error = nextError;
    nextError = null;
    if (error != null) throw error;
  }
}
