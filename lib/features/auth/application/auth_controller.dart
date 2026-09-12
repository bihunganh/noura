import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/errors/safe_error_mapper.dart';
import '../../onboarding/application/onboarding_controller.dart';
import '../../onboarding/domain/onboarding_persistence_gateway.dart';
import '../../profile/application/nickname_draft_controller.dart';
import '../../profile/data/supabase_profile_gateway.dart';
import '../../profile/domain/nickname_validator.dart';
import '../../profile/domain/profile_gateway.dart';
import '../data/supabase_authentication_gateway.dart';
import '../domain/auth_models.dart';
import '../domain/authentication_gateway.dart';

final supabaseClientProvider = Provider<SupabaseClient>(
  (ref) => throw StateError('SupabaseClient must be configured at startup.'),
);

final authenticationGatewayProvider = Provider<AuthenticationGateway>(
  (ref) => SupabaseAuthenticationGateway(ref.watch(supabaseClientProvider)),
);

final onboardingPersistenceGatewayProvider =
    Provider<OnboardingPersistenceGateway>(
      (ref) => throw StateError(
        'Onboarding persistence gateway must be configured.',
      ),
    );

final profileGatewayProvider = Provider<ProfileGateway>(
  (ref) => SupabaseProfileGateway(ref.watch(supabaseClientProvider)),
);

final authSignInTimeoutProvider = Provider<Duration>(
  (ref) => const Duration(seconds: 15),
);

enum AuthTransientScope { signIn, signUp, otp, onboarding, nickname }

class AuthViewState {
  const AuthViewState({
    this.session = const AuthSessionState.bootstrapping(),
    this.isSubmitting = false,
    this.isResending = false,
    this.errorMessage,
    this.errorScope,
    this.errorOwner,
    this.persistenceFailed = false,
    this.resendSecondsRemaining = 0,
  });

  final AuthSessionState session;
  final bool isSubmitting;
  final bool isResending;
  final String? errorMessage;
  final AuthTransientScope? errorScope;
  final int? errorOwner;
  final bool persistenceFailed;
  final int resendSecondsRemaining;

  AuthViewState copyWith({
    AuthSessionState? session,
    bool? isSubmitting,
    bool? isResending,
    String? errorMessage,
    AuthTransientScope? errorScope,
    int? errorOwner,
    bool clearError = false,
    bool? persistenceFailed,
    int? resendSecondsRemaining,
  }) => AuthViewState(
    session: session ?? this.session,
    isSubmitting: isSubmitting ?? this.isSubmitting,
    isResending: isResending ?? this.isResending,
    errorMessage: clearError ? null : errorMessage ?? this.errorMessage,
    errorScope: clearError ? null : errorScope ?? this.errorScope,
    errorOwner: clearError ? null : errorOwner ?? this.errorOwner,
    persistenceFailed: persistenceFailed ?? this.persistenceFailed,
    resendSecondsRemaining:
        resendSecondsRemaining ?? this.resendSecondsRemaining,
  );

  String? errorFor(AuthTransientScope scope, int owner) =>
      errorScope == scope && errorOwner == owner ? errorMessage : null;
}

final authControllerProvider = NotifierProvider<AuthController, AuthViewState>(
  AuthController.new,
);

class AuthController extends Notifier<AuthViewState> {
  static const missingProfileMessage =
      'Your account profile is unavailable. Retry or sign out.';

  StreamSubscription<AuthUserSession?>? _subscription;
  Timer? _cooldownTimer;
  bool _verificationInProgress = false;
  bool _disposed = false;
  int _sessionResolutionGeneration = 0;
  String? _latestSessionUserId;
  int _nextTransientOwner = 0;
  int _nextTransientRequest = 0;
  final Map<int, int> _transientRequests = <int, int>{};
  final Map<int, AuthTransientScope> _transientScopes =
      <int, AuthTransientScope>{};
  int? _submittingOwner;
  int? _resendingOwner;

  AuthenticationGateway get _auth => ref.read(authenticationGatewayProvider);

  int openTransientScope(AuthTransientScope scope) {
    final owner = ++_nextTransientOwner;
    _transientRequests[owner] = 0;
    _transientScopes[owner] = scope;
    return owner;
  }

  void clearTransientScope(int owner) {
    _transientRequests[owner] = ++_nextTransientRequest;
    if (_disposed) return;
    final ownsSubmission = _submittingOwner == owner;
    final ownsResend = _resendingOwner == owner;
    if (ownsSubmission) _submittingOwner = null;
    if (ownsResend) _resendingOwner = null;
    final ownsError = state.errorOwner == owner;
    final scope = _transientScopes[owner];
    final ownsPersistenceState =
        scope == AuthTransientScope.otp ||
        scope == AuthTransientScope.onboarding ||
        scope == AuthTransientScope.nickname;
    if (ownsSubmission || ownsResend || ownsError || ownsPersistenceState) {
      state = state.copyWith(
        isSubmitting: ownsSubmission ? false : null,
        isResending: ownsResend ? false : null,
        persistenceFailed: ownsPersistenceState ? false : null,
        clearError: ownsError,
      );
    }
  }

  void closeTransientScope(int owner) {
    clearTransientScope(owner);
    _transientRequests.remove(owner);
    _transientScopes.remove(owner);
  }

  @override
  AuthViewState build() {
    ref.onDispose(() {
      _disposed = true;
      _invalidateSessionResolutions();
      _subscription?.cancel();
      _cooldownTimer?.cancel();
      _cooldownTimer = null;
    });
    Future.microtask(_bootstrap);
    return const AuthViewState();
  }

  Future<void> _bootstrap() async {
    await _subscription?.cancel();
    if (_disposed) return;
    _subscription = _auth.sessionChanges.listen(
      (session) {
        if (_disposed || _verificationInProgress) return;
        if (session == null) {
          _setSignedOut();
        } else {
          unawaited(_resolveSession(session));
        }
      },
      onError: (Object error, StackTrace stackTrace) {
        if (_disposed) return;
        _invalidateSessionResolutions();
        _stopCooldown();
        state = state.copyWith(
          session: AuthSessionState(
            status: AuthStatus.failure,
            message: SafeErrorMapper.auth(error).message,
          ),
          persistenceFailed: false,
        );
      },
    );
    final session = _auth.currentSession;
    if (session == null) {
      _setSignedOut();
    } else {
      await _resolveSession(session);
    }
  }

  Future<void> retryBootstrap() async {
    _invalidateSessionResolutions();
    state = state.copyWith(
      session: const AuthSessionState.bootstrapping(),
      clearError: true,
    );
    await _bootstrap();
  }

  Future<void> _resolveSession(AuthUserSession session) async {
    _stopCooldown();
    final generation = _invalidateSessionResolutions(session.userId);
    try {
      final profile = await _auth.getProfileAccessState();
      if (!_isCurrentResolution(generation, session.userId)) return;
      if (profile.status == OnboardingProfileStatus.missing) {
        state = state.copyWith(
          session: AuthSessionState(
            status: AuthStatus.failure,
            userId: session.userId,
            message: missingProfileMessage,
          ),
          persistenceFailed: false,
        );
        return;
      }
      state = state.copyWith(
        session: AuthSessionState(
          status: switch (profile.status) {
            OnboardingProfileStatus.incomplete => AuthStatus.signedInIncomplete,
            OnboardingProfileStatus.nicknameRequired =>
              AuthStatus.signedInNeedsNickname,
            OnboardingProfileStatus.complete => AuthStatus.signedInComplete,
            OnboardingProfileStatus.missing => AuthStatus.failure,
          },
          userId: session.userId,
          nickname: profile.nickname,
        ),
        clearError: true,
      );
    } catch (error) {
      if (!_isCurrentResolution(generation, session.userId)) return;
      state = state.copyWith(
        session: AuthSessionState(
          status: AuthStatus.failure,
          userId: session.userId,
          message: SafeErrorMapper.auth(error).message,
        ),
      );
    }
  }

  Future<bool> signUp({
    required String email,
    required String password,
    int? operationOwner,
  }) async {
    if (state.isSubmitting) return false;
    final (owner, request) = _startTransientRequest(operationOwner);
    _submittingOwner = owner;
    state = state.copyWith(isSubmitting: true, clearError: true);
    try {
      final outcome = await _auth.signUp(email: email, password: password);
      if (!_isTransientRequestCurrent(owner, request)) {
        if (outcome.session != null) await _resolveSession(outcome.session!);
        return outcome.session != null;
      }
      if (outcome.requiresConfirmation) {
        _invalidateSessionResolutions();
        state = state.copyWith(
          session: AuthSessionState(
            status: AuthStatus.signedOut,
            pendingEmail: email,
          ),
        );
        _startCooldown();
        return true;
      }
      if (outcome.session == null) {
        throw const AuthFailure('A session was not created.');
      }
      await _resolveSession(outcome.session!);
      return true;
    } catch (error) {
      _setTransientError(
        message: SafeErrorMapper.auth(
          error,
          operation: AuthErrorOperation.signUp,
        ).message,
        scope: AuthTransientScope.signUp,
        owner: owner,
        request: request,
      );
      return false;
    } finally {
      if (_submittingOwner == owner &&
          _isTransientRequestCurrent(owner, request)) {
        _submittingOwner = null;
        state = state.copyWith(isSubmitting: false);
      }
    }
  }

  Future<bool> signIn({
    required String email,
    required String password,
    int? operationOwner,
  }) async {
    if (state.isSubmitting) return false;
    final (owner, request) = _startTransientRequest(operationOwner);
    _submittingOwner = owner;
    state = state.copyWith(isSubmitting: true, clearError: true);
    try {
      final session = await _auth
          .signIn(email: email, password: password)
          .timeout(ref.read(authSignInTimeoutProvider));
      await _resolveSession(session);
      return true;
    } catch (error) {
      if (state.session.isSignedIn) return true;
      final failure = SafeErrorMapper.auth(error);
      if (_isTransientRequestCurrent(owner, request)) {
        state = state.copyWith(
          session: failure.emailUnconfirmed
              ? AuthSessionState(
                  status: AuthStatus.signedOut,
                  pendingEmail: email,
                )
              : state.session,
        );
      }
      _setTransientError(
        message: failure.message,
        scope: AuthTransientScope.signIn,
        owner: owner,
        request: request,
      );
      return false;
    } finally {
      if (!_disposed &&
          _submittingOwner == owner &&
          _isTransientRequestCurrent(owner, request)) {
        _submittingOwner = null;
        state = state.copyWith(isSubmitting: false);
      }
    }
  }

  Future<bool> verifyOtp(String token, {int? operationOwner}) async {
    if (state.isSubmitting || token.length != 6) return false;
    final email = state.session.pendingEmail;
    if (email == null) return false;
    final (owner, request) = _startTransientRequest(operationOwner);
    _submittingOwner = owner;
    _verificationInProgress = true;
    state = state.copyWith(
      isSubmitting: true,
      clearError: true,
      persistenceFailed: false,
    );
    try {
      final session = await _auth.verifySignupOtp(email: email, token: token);
      if (!_isTransientRequestCurrent(owner, request)) {
        await _resolveSession(session);
        return true;
      }
      _stopCooldown();
      _invalidateSessionResolutions(session.userId);
      state = state.copyWith(
        session: AuthSessionState(
          status: AuthStatus.signedInIncomplete,
          userId: session.userId,
          pendingEmail: email,
        ),
      );
      return await _persistAuthenticatedDraftWithinRequest(
        owner: owner,
        request: request,
        scope: AuthTransientScope.otp,
      );
    } catch (error) {
      _setTransientError(
        message: SafeErrorMapper.auth(error).message,
        scope: AuthTransientScope.otp,
        owner: owner,
        request: request,
      );
      return false;
    } finally {
      _verificationInProgress = false;
      if (_submittingOwner == owner &&
          _isTransientRequestCurrent(owner, request)) {
        _submittingOwner = null;
        state = state.copyWith(isSubmitting: false);
      }
    }
  }

  Future<bool> retryPersistence({int? operationOwner}) =>
      _persistAuthenticatedDraft(
        operationOwner: operationOwner,
        scope: AuthTransientScope.otp,
      );

  Future<bool> completeSignedInOnboarding({int? operationOwner}) async {
    if (state.session.status == AuthStatus.signedInComplete) return true;
    if (state.session.status != AuthStatus.signedInIncomplete ||
        state.isSubmitting) {
      return false;
    }
    return _persistAuthenticatedDraft(
      operationOwner: operationOwner,
      scope: AuthTransientScope.onboarding,
    );
  }

  Future<bool> submitNickname(String nickname, {int? operationOwner}) async {
    if (state.session.status != AuthStatus.signedInNeedsNickname ||
        state.session.userId == null ||
        state.isSubmitting) {
      return false;
    }
    final validationError = NicknameValidator.validate(nickname);
    final (owner, request) = _startTransientRequest(operationOwner);
    if (validationError != null) {
      _setTransientError(
        message: validationError,
        scope: AuthTransientScope.nickname,
        owner: owner,
        request: request,
      );
      return false;
    }
    _submittingOwner = owner;
    state = state.copyWith(
      isSubmitting: true,
      persistenceFailed: false,
      clearError: true,
    );
    try {
      final savedNickname = await ref
          .read(profileGatewayProvider)
          .updateNickname(NicknameValidator.normalize(nickname));
      if (!_isTransientRequestCurrent(owner, request)) return false;
      ref.read(nicknameDraftControllerProvider.notifier).reset();
      state = state.copyWith(
        persistenceFailed: false,
        session: AuthSessionState(
          status: AuthStatus.signedInComplete,
          userId: state.session.userId,
          nickname: savedNickname,
        ),
        clearError: true,
      );
      return true;
    } catch (error) {
      if (_isTransientRequestCurrent(owner, request)) {
        state = state.copyWith(persistenceFailed: true);
      }
      _setTransientError(
        message: SafeErrorMapper.persistence(error),
        scope: AuthTransientScope.nickname,
        owner: owner,
        request: request,
      );
      return false;
    } finally {
      if (_submittingOwner == owner &&
          _isTransientRequestCurrent(owner, request)) {
        _submittingOwner = null;
        state = state.copyWith(isSubmitting: false);
      }
    }
  }

  Future<bool> _persistAuthenticatedDraft({
    int? operationOwner,
    AuthTransientScope scope = AuthTransientScope.onboarding,
  }) async {
    if (state.isSubmitting ||
        state.session.status != AuthStatus.signedInIncomplete ||
        state.session.userId == null) {
      return false;
    }
    final (owner, request) = _startTransientRequest(operationOwner);
    _submittingOwner = owner;
    state = state.copyWith(isSubmitting: true, clearError: true);
    try {
      return await _persistAuthenticatedDraftWithinRequest(
        owner: owner,
        request: request,
        scope: scope,
      );
    } finally {
      if (_submittingOwner == owner &&
          _isTransientRequestCurrent(owner, request)) {
        _submittingOwner = null;
        state = state.copyWith(isSubmitting: false);
      }
    }
  }

  Future<bool> _persistAuthenticatedDraftWithinRequest({
    required int owner,
    required int request,
    required AuthTransientScope scope,
  }) async {
    if (!_isTransientRequestCurrent(owner, request) ||
        state.session.status != AuthStatus.signedInIncomplete ||
        state.session.userId == null) {
      return false;
    }
    final profile = ref.read(onboardingControllerProvider);
    if (profile.dailyPlan == null) {
      state = state.copyWith(persistenceFailed: true);
      _setTransientError(
        message:
            'Your onboarding draft is no longer available. Please start again.',
        scope: scope,
        owner: owner,
        request: request,
      );
      return false;
    }
    final nicknameDraft = ref.read(nicknameDraftControllerProvider);
    if (!NicknameValidator.isValid(state.session.nickname) &&
        !NicknameValidator.isValid(nicknameDraft)) {
      state = state.copyWith(persistenceFailed: true);
      _setTransientError(
        message: 'Choose a nickname before saving your plan.',
        scope: scope,
        owner: owner,
        request: request,
      );
      return false;
    }
    try {
      var nickname = state.session.nickname;
      if (!NicknameValidator.isValid(nickname)) {
        nickname = await ref
            .read(profileGatewayProvider)
            .updateNickname(NicknameValidator.normalize(nicknameDraft));
        if (!_isTransientRequestCurrent(owner, request)) return false;
        state = state.copyWith(
          session: state.session.copyWith(nickname: nickname),
        );
      }
      await ref
          .read(onboardingPersistenceGatewayProvider)
          .completeOnboarding(profile);
      if (!_isTransientRequestCurrent(owner, request)) return false;
      ref.read(onboardingControllerProvider.notifier).markCompleted();
      ref.read(nicknameDraftControllerProvider.notifier).reset();
      state = state.copyWith(
        persistenceFailed: false,
        session: AuthSessionState(
          status: AuthStatus.signedInComplete,
          userId: state.session.userId,
          nickname: nickname,
        ),
        clearError: true,
      );
      _stopCooldown();
      return true;
    } catch (error) {
      if (_isTransientRequestCurrent(owner, request)) {
        state = state.copyWith(persistenceFailed: true);
      }
      _setTransientError(
        message: SafeErrorMapper.persistence(error),
        scope: scope,
        owner: owner,
        request: request,
      );
      return false;
    }
  }

  Future<bool> resendOtp({int? operationOwner}) async {
    if (state.isResending || state.resendSecondsRemaining > 0) return false;
    final email = state.session.pendingEmail;
    if (email == null) return false;
    final (owner, request) = _startTransientRequest(operationOwner);
    _resendingOwner = owner;
    state = state.copyWith(isResending: true, clearError: true);
    try {
      await _auth.resendSignupOtp(email: email);
      if (_isTransientRequestCurrent(owner, request)) _startCooldown();
      return true;
    } catch (error) {
      _setTransientError(
        message: SafeErrorMapper.auth(error).message,
        scope: AuthTransientScope.otp,
        owner: owner,
        request: request,
      );
      return false;
    } finally {
      if (_resendingOwner == owner &&
          _isTransientRequestCurrent(owner, request)) {
        _resendingOwner = null;
        state = state.copyWith(isResending: false);
      }
    }
  }

  void prepareOtpForEmail(String email) {
    _invalidateSessionResolutions();
    state = state.copyWith(
      session: AuthSessionState(
        status: AuthStatus.signedOut,
        pendingEmail: email,
      ),
      persistenceFailed: false,
      clearError: true,
    );
    _startCooldown();
  }

  void clearPendingSignup() {
    if (_disposed) return;
    _invalidateSessionResolutions();
    _stopCooldown();
    state = state.copyWith(
      session: const AuthSessionState(status: AuthStatus.signedOut),
      isSubmitting: false,
      isResending: false,
      persistenceFailed: false,
      resendSecondsRemaining: 0,
      clearError: true,
    );
  }

  Future<bool> signOut() async {
    if (state.isSubmitting) return false;
    _invalidateSessionResolutions();
    state = state.copyWith(isSubmitting: true, clearError: true);
    try {
      await _auth.signOut();
      _invalidateSessionResolutions();
      _stopCooldown();
      ref.read(onboardingControllerProvider.notifier).reset();
      ref.read(nicknameDraftControllerProvider.notifier).reset();
      state = const AuthViewState(
        session: AuthSessionState(status: AuthStatus.signedOut),
      );
      return true;
    } catch (error) {
      state = state.copyWith(
        isSubmitting: false,
        errorMessage: SafeErrorMapper.auth(error).message,
      );
      return false;
    }
  }

  void _startCooldown() {
    _cooldownTimer?.cancel();
    state = state.copyWith(resendSecondsRemaining: 60);
    _cooldownTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (_disposed || !identical(_cooldownTimer, timer)) {
        timer.cancel();
        return;
      }
      final next = state.resendSecondsRemaining - 1;
      state = state.copyWith(resendSecondsRemaining: next);
      if (next <= 0) {
        timer.cancel();
        _cooldownTimer = null;
      }
    });
  }

  int _invalidateSessionResolutions([String? latestUserId]) {
    _latestSessionUserId = latestUserId;
    return ++_sessionResolutionGeneration;
  }

  bool _isCurrentResolution(int generation, String userId) =>
      !_disposed &&
      generation == _sessionResolutionGeneration &&
      userId == _latestSessionUserId;

  void _setSignedOut() {
    _invalidateSessionResolutions();
    _stopCooldown();
    state = state.copyWith(
      session: const AuthSessionState(status: AuthStatus.signedOut),
      persistenceFailed: false,
      clearError: true,
    );
  }

  void _stopCooldown() {
    _cooldownTimer?.cancel();
    _cooldownTimer = null;
    if (!_disposed && state.resendSecondsRemaining != 0) {
      state = state.copyWith(resendSecondsRemaining: 0);
    }
  }

  (int, int) _startTransientRequest(int? operationOwner) {
    final owner = operationOwner ?? 0;
    final request = ++_nextTransientRequest;
    _transientRequests[owner] = request;
    return (owner, request);
  }

  bool _isTransientRequestCurrent(int owner, int request) =>
      _transientRequests[owner] == request;

  void _setTransientError({
    required String message,
    required AuthTransientScope scope,
    required int owner,
    required int request,
  }) {
    if (!_isTransientRequestCurrent(owner, request)) return;
    state = state.copyWith(
      errorMessage: message,
      errorScope: scope,
      errorOwner: owner,
    );
  }
}
