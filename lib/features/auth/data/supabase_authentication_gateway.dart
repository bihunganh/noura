import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/errors/safe_error_mapper.dart';
import '../../profile/domain/nickname_validator.dart';
import '../domain/auth_models.dart';
import '../domain/authentication_gateway.dart';
import 'session_transition.dart';

class SupabaseAuthenticationGateway implements AuthenticationGateway {
  SupabaseAuthenticationGateway(this._client);

  final SupabaseClient _client;
  // The SDK replays its current auth state to every upstream subscriber.
  // Share one subscription so late-mounted feature controllers receive only
  // future transitions, after AuthController has consumed the initial replay.
  late final Stream<AuthUserSession?> _sessionChanges = _client
      .auth
      .onAuthStateChange
      .map((event) => _mapSession(event.session))
      .asBroadcastStream();

  @override
  AuthUserSession? get currentSession =>
      _mapSession(_client.auth.currentSession);

  @override
  Stream<AuthUserSession?> get sessionChanges => _sessionChanges;

  @override
  Future<SignUpOutcome> signUp({
    required String email,
    required String password,
  }) async {
    try {
      final response = await SessionTransition.of(
        _client.auth,
      ).enter(() => _client.auth.signUp(email: email, password: password));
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
      final response = await SessionTransition.of(_client.auth).enter(
        () => _client.auth.verifyOTP(
          email: email,
          token: token,
          type: OtpType.signup,
        ),
      );
      final session = _mapSession(response.session);
      if (session == null) {
        throw const AuthFailure(
          'Chưa đăng nhập được sau khi xác nhận. Vui lòng thử lại.',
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
      final response = await SessionTransition.of(_client.auth).enter(
        () => _client.auth.signInWithPassword(email: email, password: password),
      );
      final session = _mapSession(response.session);
      if (session == null) {
        throw const AuthFailure('Chưa thể đăng nhập. Vui lòng thử lại.');
      }
      return session;
    } catch (error) {
      throw SafeErrorMapper.auth(error);
    }
  }

  @override
  Future<ProfileAccessState> getProfileAccessState() async {
    try {
      final row = await _client
          .from('profiles')
          .select('onboarding_completed_at,nickname')
          .maybeSingle();
      if (row == null) {
        return const ProfileAccessState(
          status: OnboardingProfileStatus.missing,
        );
      }
      final rawNickname = row['nickname'];
      final nickname = rawNickname is String
          ? NicknameValidator.normalize(rawNickname)
          : null;
      if (row['onboarding_completed_at'] == null) {
        return ProfileAccessState(
          status: OnboardingProfileStatus.incomplete,
          nickname: NicknameValidator.isValid(nickname) ? nickname : null,
        );
      }
      if (!NicknameValidator.isValid(nickname)) {
        return const ProfileAccessState(
          status: OnboardingProfileStatus.nicknameRequired,
        );
      }
      return ProfileAccessState(
        status: OnboardingProfileStatus.complete,
        nickname: nickname,
      );
    } catch (error) {
      throw SafeErrorMapper.auth(error);
    }
  }

  @override
  Future<void> signOut() async {
    try {
      await SessionTransition.of(_client.auth).signOut(_client.auth);
    } catch (error) {
      throw SafeErrorMapper.auth(error);
    }
  }

  AuthUserSession? _mapSession(Session? session) =>
      session == null ? null : AuthUserSession(userId: session.user.id);
}
