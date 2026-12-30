enum AuthStatus {
  bootstrapping,
  signedOut,
  signedInIncomplete,
  signedInNeedsNickname,
  signedInComplete,
  failure,
}

enum OnboardingProfileStatus { missing, incomplete, nicknameRequired, complete }

class AuthSessionState {
  const AuthSessionState({
    required this.status,
    this.userId,
    this.pendingEmail,
    this.recoveringEmail = false,
    this.message,
    this.nickname,
  });

  const AuthSessionState.bootstrapping()
    : this(status: AuthStatus.bootstrapping);

  final AuthStatus status;
  final String? userId;
  final String? pendingEmail;
  final bool recoveringEmail;
  final String? message;
  final String? nickname;

  bool get isSignedIn =>
      status == AuthStatus.signedInIncomplete ||
      status == AuthStatus.signedInNeedsNickname ||
      status == AuthStatus.signedInComplete;
  bool get onboardingComplete => status == AuthStatus.signedInComplete;

  AuthSessionState copyWith({
    AuthStatus? status,
    String? userId,
    String? pendingEmail,
    bool clearPendingEmail = false,
    String? message,
    String? nickname,
  }) => AuthSessionState(
    status: status ?? this.status,
    userId: userId ?? this.userId,
    pendingEmail: clearPendingEmail ? null : pendingEmail ?? this.pendingEmail,
    recoveringEmail: !clearPendingEmail && recoveringEmail,
    message: message,
    nickname: nickname ?? this.nickname,
  );
}

class ProfileAccessState {
  const ProfileAccessState({required this.status, this.nickname});

  final OnboardingProfileStatus status;
  final String? nickname;
}

class AuthUserSession {
  const AuthUserSession({required this.userId});
  final String userId;
}

class SignUpOutcome {
  const SignUpOutcome({required this.requiresConfirmation, this.session});
  final bool requiresConfirmation;
  final AuthUserSession? session;
}

class AuthFailure implements Exception {
  const AuthFailure(this.message, {this.emailUnconfirmed = false});
  final String message;
  final bool emailUnconfirmed;
}
