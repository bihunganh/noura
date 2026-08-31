enum AuthStatus {
  bootstrapping,
  signedOut,
  signedInIncomplete,
  signedInComplete,
  failure,
}

enum OnboardingProfileStatus { missing, incomplete, complete }

class AuthSessionState {
  const AuthSessionState({
    required this.status,
    this.userId,
    this.pendingEmail,
    this.message,
  });

  const AuthSessionState.bootstrapping()
    : this(status: AuthStatus.bootstrapping);

  final AuthStatus status;
  final String? userId;
  final String? pendingEmail;
  final String? message;

  bool get isSignedIn =>
      status == AuthStatus.signedInIncomplete ||
      status == AuthStatus.signedInComplete;
  bool get onboardingComplete => status == AuthStatus.signedInComplete;

  AuthSessionState copyWith({
    AuthStatus? status,
    String? userId,
    String? pendingEmail,
    bool clearPendingEmail = false,
    String? message,
  }) => AuthSessionState(
    status: status ?? this.status,
    userId: userId ?? this.userId,
    pendingEmail: clearPendingEmail ? null : pendingEmail ?? this.pendingEmail,
    message: message,
  );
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
