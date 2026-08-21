import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/errors/safe_error_mapper.dart';
import '../../onboarding/application/onboarding_controller.dart';
import '../../onboarding/domain/onboarding_persistence_gateway.dart';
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

class AuthViewState {
  const AuthViewState({
    this.session = const AuthSessionState.bootstrapping(),
    this.isSubmitting = false,
    this.isResending = false,
    this.errorMessage,
    this.persistenceFailed = false,
    this.resendSecondsRemaining = 0,
  });

  final AuthSessionState session;
  final bool isSubmitting;
  final bool isResending;
  final String? errorMessage;
  final bool persistenceFailed;
  final int resendSecondsRemaining;

  AuthViewState copyWith({
    AuthSessionState? session,
    bool? isSubmitting,
    bool? isResending,
    String? errorMessage,
    bool clearError = false,
    bool? persistenceFailed,
    int? resendSecondsRemaining,
  }) => AuthViewState(
    session: session ?? this.session,
    isSubmitting: isSubmitting ?? this.isSubmitting,
    isResending: isResending ?? this.isResending,
    errorMessage: clearError ? null : errorMessage ?? this.errorMessage,
    persistenceFailed: persistenceFailed ?? this.persistenceFailed,
    resendSecondsRemaining:
        resendSecondsRemaining ?? this.resendSecondsRemaining,
  );
}

final authControllerProvider = NotifierProvider<AuthController, AuthViewState>(
  AuthController.new,
);

class AuthController extends Notifier<AuthViewState> {
  StreamSubscription<AuthUserSession?>? _subscription;
  Timer? _cooldownTimer;
  bool _verificationInProgress = false;
  bool _disposed = false;
  int _sessionResolutionGeneration = 0;
  String? _latestSessionUserId;

  AuthenticationGateway get _auth => ref.read(authenticationGatewayProvider);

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
      final complete = await _auth.hasCompletedOnboarding();
      if (!_isCurrentResolution(generation, session.userId)) return;
      state = state.copyWith(
        session: AuthSessionState(
          status: complete
              ? AuthStatus.signedInComplete
              : AuthStatus.signedInIncomplete,
          userId: session.userId,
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

  Future<bool> signUp({required String email, required String password}) async {
    if (state.isSubmitting) return false;
    state = state.copyWith(isSubmitting: true, clearError: true);
    try {
      final outcome = await _auth.signUp(email: email, password: password);
      if (outcome.requiresConfirmation) {
        _invalidateSessionResolutions();
        state = state.copyWith(
          isSubmitting: false,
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
      state = state.copyWith(isSubmitting: false);
      await _resolveSession(outcome.session!);
      return true;
    } catch (error) {
      state = state.copyWith(
        isSubmitting: false,
        errorMessage: SafeErrorMapper.auth(
          error,
          operation: AuthErrorOperation.signUp,
        ).message,
      );
      return false;
    }
  }

  Future<bool> signIn({required String email, required String password}) async {
    if (state.isSubmitting) return false;
    state = state.copyWith(isSubmitting: true, clearError: true);
    try {
      final session = await _auth.signIn(email: email, password: password);
      state = state.copyWith(isSubmitting: false);
      await _resolveSession(session);
      return true;
    } catch (error) {
      final failure = SafeErrorMapper.auth(error);
      state = state.copyWith(
        isSubmitting: false,
        errorMessage: failure.message,
        session: failure.emailUnconfirmed
            ? AuthSessionState(
                status: AuthStatus.signedOut,
                pendingEmail: email,
              )
            : state.session,
      );
      return false;
    }
  }

  Future<bool> verifyOtp(String token) async {
    if (state.isSubmitting || token.length != 6) return false;
    final email = state.session.pendingEmail;
    if (email == null) return false;
    _verificationInProgress = true;
    state = state.copyWith(
      isSubmitting: true,
      clearError: true,
      persistenceFailed: false,
    );
    try {
      final session = await _auth.verifySignupOtp(email: email, token: token);
      _stopCooldown();
      _invalidateSessionResolutions(session.userId);
      state = state.copyWith(
        session: AuthSessionState(
          status: AuthStatus.signedInIncomplete,
          userId: session.userId,
          pendingEmail: email,
        ),
      );
      return await _persistDraft();
    } catch (error) {
      state = state.copyWith(
        isSubmitting: false,
        errorMessage: SafeErrorMapper.auth(error).message,
      );
      return false;
    } finally {
      _verificationInProgress = false;
    }
  }

  Future<bool> retryPersistence() => _persistDraft();

  Future<bool> _persistDraft() async {
    if (state.isSubmitting && state.persistenceFailed) return false;
    final profile = ref.read(onboardingControllerProvider);
    if (profile.dailyPlan == null) {
      state = state.copyWith(
        isSubmitting: false,
        persistenceFailed: true,
        errorMessage:
            'Your onboarding draft is no longer available. Please start again.',
      );
      return false;
    }
    state = state.copyWith(isSubmitting: true, clearError: true);
    try {
      await ref
          .read(onboardingPersistenceGatewayProvider)
          .completeOnboarding(profile);
      ref.read(onboardingControllerProvider.notifier).markCompleted();
      state = state.copyWith(
        isSubmitting: false,
        persistenceFailed: false,
        session: AuthSessionState(
          status: AuthStatus.signedInComplete,
          userId: state.session.userId,
        ),
        clearError: true,
      );
      _stopCooldown();
      return true;
    } catch (error) {
      state = state.copyWith(
        isSubmitting: false,
        persistenceFailed: true,
        errorMessage: SafeErrorMapper.persistence(error),
      );
      return false;
    }
  }

  Future<bool> resendOtp() async {
    if (state.isResending || state.resendSecondsRemaining > 0) return false;
    final email = state.session.pendingEmail;
    if (email == null) return false;
    state = state.copyWith(isResending: true, clearError: true);
    try {
      await _auth.resendSignupOtp(email: email);
      state = state.copyWith(isResending: false);
      _startCooldown();
      return true;
    } catch (error) {
      state = state.copyWith(
        isResending: false,
        errorMessage: SafeErrorMapper.auth(error).message,
      );
      return false;
    }
  }

  void prepareOtpForEmail(String email) {
    _invalidateSessionResolutions();
    state = state.copyWith(
      session: AuthSessionState(
        status: AuthStatus.signedOut,
        pendingEmail: email,
      ),
      clearError: true,
    );
    _startCooldown();
  }

  void clearPendingSignup() {
    _invalidateSessionResolutions();
    _stopCooldown();
    state = state.copyWith(
      session: const AuthSessionState(status: AuthStatus.signedOut),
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
}
