import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/errors/safe_error_mapper.dart';
import '../domain/auth_models.dart';
import '../domain/authentication_gateway.dart';

class SupabaseAuthenticationGateway implements AuthenticationGateway {
  SupabaseAuthenticationGateway(this._client);

  final SupabaseClient _client;

  @override
  AuthUserSession? get currentSession =>
      _mapSession(_client.auth.currentSession);

  @override
  Stream<AuthUserSession?> get sessionChanges =>
      _client.auth.onAuthStateChange.map((event) => _mapSession(event.session));

  @override
  Future<SignUpOutcome> signUp({
    required String email,
    required String password,
  }) async {
    try {
      final response = await _client.auth.signUp(
        email: email,
        password: password,
      );
      final session = _mapSession(response.session);
      return SignUpOutcome(
        requiresConfirmation: session == null,
        session: session,
      );
    } catch (error) {
      throw SafeErrorMapper.auth(error, operation: AuthErrorOperation.signUp);
    }
  }

  @override
  Future<AuthUserSession> verifySignupOtp({
    required String email,
    required String token,
  }) async {
    try {
      final response = await _client.auth.verifyOTP(
        email: email,
        token: token,
        type: OtpType.signup,
      );
      final session = _mapSession(response.session);
      if (session == null) {
        throw const AuthFailure(
          'Verification did not create a session. Please try again.',
        );
      }
      return session;
    } catch (error) {
      throw SafeErrorMapper.auth(error);
    }
  }

  @override
  Future<void> resendSignupOtp({required String email}) async {
    try {
      await _client.auth.resend(type: OtpType.signup, email: email);
    } catch (error) {
      throw SafeErrorMapper.auth(error);
    }
  }

  @override
  Future<AuthUserSession> signIn({
    required String email,
    required String password,
  }) async {
    try {
      final response = await _client.auth.signInWithPassword(
        email: email,
        password: password,
      );
      final session = _mapSession(response.session);
      if (session == null) {
        throw const AuthFailure('Sign in did not create a session.');
      }
      return session;
    } catch (error) {
      throw SafeErrorMapper.auth(error);
    }
  }

  @override
  Future<OnboardingProfileStatus> getOnboardingProfileStatus() async {
    try {
      final row = await _client
          .from('profiles')
          .select('onboarding_completed_at')
          .maybeSingle();
      if (row == null) return OnboardingProfileStatus.missing;
      return row['onboarding_completed_at'] == null
          ? OnboardingProfileStatus.incomplete
          : OnboardingProfileStatus.complete;
    } catch (error) {
      throw SafeErrorMapper.auth(error);
    }
  }

  @override
  Future<void> signOut() async {
    try {
      await _client.auth.signOut();
    } catch (error) {
      throw SafeErrorMapper.auth(error);
    }
  }

  AuthUserSession? _mapSession(Session? session) =>
      session == null ? null : AuthUserSession(userId: session.user.id);
}
