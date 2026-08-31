import 'auth_models.dart';

abstract interface class AuthenticationGateway {
  AuthUserSession? get currentSession;
  Stream<AuthUserSession?> get sessionChanges;
  Future<SignUpOutcome> signUp({
    required String email,
    required String password,
  });
  Future<AuthUserSession> verifySignupOtp({
    required String email,
    required String token,
  });
  Future<void> resendSignupOtp({required String email});
  Future<AuthUserSession> signIn({
    required String email,
    required String password,
  });
  Future<OnboardingProfileStatus> getOnboardingProfileStatus();
  Future<void> signOut();
}
