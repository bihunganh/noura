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
import '../data/social_auth.dart';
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

// Invalidate mounted form controllers too, even for A -> null -> A in one frame.
final onboardingDraftIdentityProvider = Provider<Object>((ref) => Object());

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
      'Không tải được hồ sơ. Hãy thử lại hoặc đăng xuất.';

  StreamSubscription<AuthUserSession?>? _subscription;
  Timer? _cooldownTimer;
  bool _verificationInProgress = false;
  bool _disposed = false;
  int _sessionResolutionGeneration = 0;
  int? _pendingProfileLookup;
  int? _pendingSignOut;
  int? _nicknameEditGeneration;
  String? _latestSessionUserId;
  // Keep the owner through bootstrap and error states that omit session.userId.
  // A guest draft can be claimed by the first authenticated user.
  String? _draftOwner;

  void _discardOwnedDraft() {
    _draftOwner = null;
    _pendingSignOut = null;
    _transientRequests.clear();
    _submittingOwner = null;
    _resendingOwner = null;
    ref.read(onboardingControllerProvider.notifier).reset();
    ref.read(nicknameDraftControllerProvider.notifier).reset();
    ref.invalidate(onboardingDraftIdentityProvider);
  }

  bool _ownsDraft(String? userId) =>
      !_disposed &&
      userId != null &&
      userId == _draftOwner &&
      state.session.userId == userId &&
      _auth.currentSession?.userId == userId;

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
        if (_disposed) return;
        // OTP owns its initial sign-in event, never a later logout/switch
        // while nickname or onboarding writes are in flight.
        if (_verificationInProgress &&
            session != null &&
            (_draftOwner == null || _draftOwner == session.userId)) {
          return;
        }
        _verificationInProgress = false;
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
    _pendingProfileLookup = generation;
    if (_draftOwner != null && _draftOwner != session.userId) {
      _discardOwnedDraft();
      state = const AuthViewState();
    }
    _draftOwner = session.userId;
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
    } finally {
      if (_pendingProfileLookup == generation) _pendingProfileLookup = null;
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
      // A response may arrive after SDK logout or a different sign-in.
      // Never start a profile lookup (or switch back to OTP) for that result.
      if (_disposed ||
          _auth.currentSession?.userId != outcome.session?.userId) {
        return false;
      }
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
        throw const AuthFailure('Chưa tạo được phiên đăng nhập.');
      }
      await _resolveSession(outcome.session!);
      return true;
    } catch (error) {
      if (_disposed || _auth.currentSession != null) return false;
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
      if (!_disposed &&
          _submittingOwner == owner &&
          _isTransientRequestCurrent(owner, request)) {
        _submittingOwner = null;
        state = state.copyWith(isSubmitting: false);
      }
    }
  }

  /// Browser launch is not proof of authentication. Only the SDK session
  /// stream can resolve the profile and unlock the existing routes.
  Future<void> openSocialAccount(
    SocialAccount account, {
    required int operationOwner,
  }) async {
    final scope = _transientScopes[operationOwner];
    final service = ref.read(socialAuthProvider);
    if (scope != AuthTransientScope.signIn &&
            scope != AuthTransientScope.signUp ||
        service == null ||
        state.session.status != AuthStatus.signedOut ||
        state.isSubmitting ||
        state.isResending ||
        _auth.currentSession != null ||
        ref.read(socialAccountsProvider).asData?.value.contains(account) !=
            true) {
      return;
    }
    final (owner, request) = _startTransientRequest(operationOwner);
    _submittingOwner = owner;
    state = state.copyWith(isSubmitting: true, clearError: true);
    try {
      final launched = await service
          .open(account)
          .timeout(ref.read(authSignInTimeoutProvider));
      if (!launched) throw StateError('Browser unavailable');
    } catch (_) {
      if (_disposed || state.session.status != AuthStatus.signedOut) return;
      _setTransientError(
        message: 'Chưa mở được ${account.label}. Hãy thử lại hoặc dùng email.',
        scope: scope!,
        owner: owner,
        request: request,
      );
    } finally {
      if (!_disposed &&
          _submittingOwner == owner &&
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
      if (_disposed || _auth.currentSession?.userId != session.userId) {
        return false;
      }
      await _resolveSession(session);
      return !_disposed && _auth.currentSession?.userId == session.userId;
    } catch (error) {
      if (_disposed) return false;
      if (state.session.isSignedIn) return true;
      if (_auth.currentSession != null) return false;
      final failure = SafeErrorMapper.auth(error);
      if (_isTransientRequestCurrent(owner, request)) {
        state = state.copyWith(
          session: failure.emailUnconfirmed
              ? AuthSessionState(
                  status: AuthStatus.signedOut,
                  pendingEmail: email,
                  recoveringEmail: true,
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
    if (state.isSubmitting ||
        state.isResending ||
        state.session.status != AuthStatus.signedOut ||
        !RegExp(r'^[0-9]{6}$').hasMatch(token)) {
      return false;
    }
    final recovering = state.session.recoveringEmail;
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
      if (_disposed) return false;
      if (_auth.currentSession?.userId != session.userId) {
        final current = _auth.currentSession;
        if (current == null) {
          _setSignedOut();
        } else {
          await _resolveSession(current);
        }
        return false;
      }
      if (!_isTransientRequestCurrent(owner, request)) {
        await _resolveSession(session);
        return true;
      }
      // Confirming an existing login must not submit a different draft.
      if (recovering ||
          ref.read(onboardingControllerProvider).dailyPlan == null) {
        await _resolveSession(session);
        return state.session.isSignedIn;
      }
      _stopCooldown();
      _draftOwner = session.userId;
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
      if (_disposed) return false;
      // The SDK stream may have delivered a valid sign-in while verification
      // owned its events. Recover that session without submitting the draft.
      final current = _auth.currentSession;
      if (current != null) {
        if (state.session.status == AuthStatus.signedOut) {
          _verificationInProgress = false;
          await _resolveSession(current);
        }
        return false;
      }
      _setTransientError(
        message: SafeErrorMapper.auth(error).message,
        scope: AuthTransientScope.otp,
        owner: owner,
        request: request,
      );
      return false;
    } finally {
      _verificationInProgress = false;
      if (!_disposed &&
          _submittingOwner == owner &&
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

  Future<String> _saveNickname(String input) async {
    final expected = NicknameValidator.normalize(input);
    final saved = await ref
        .read(profileGatewayProvider)
        .updateNickname(expected);
    if (saved != expected) throw const FormatException('Nickname mismatch');
    return saved;
  }

  /// Edits an existing profile without entering the onboarding submission flow.
  /// A delayed response cannot update a later session, even for the same user.
  Future<bool> editProfileNickname(
    String input,
    AuthSessionState expectedSession,
  ) async {
    final userId = expectedSession.userId;
    final generation = _sessionResolutionGeneration;
    if (!expectedSession.onboardingComplete ||
        userId == null ||
        _nicknameEditGeneration == generation ||
        !NicknameValidator.isValid(input)) {
      return false;
    }
    bool current() =>
        _isCurrentResolution(generation, userId) &&
        _pendingProfileLookup != generation &&
        !state.isSubmitting &&
        identical(state.session, expectedSession) &&
        _auth.currentSession?.userId == userId;

    if (!current()) return false;
    _nicknameEditGeneration = generation;
    try {
      final saved = await _saveNickname(input);
      if (!current()) return false;
      state = state.copyWith(
        session: expectedSession.copyWith(nickname: saved),
      );
      return true;
    } catch (_) {
      return false;
    } finally {
      if (_nicknameEditGeneration == generation) _nicknameEditGeneration = null;
    }
  }

  Future<bool> submitNickname(String nickname, {int? operationOwner}) async {
    final draftOwner = state.session.userId;
    if (!_ownsDraft(draftOwner)) return false;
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
      final savedNickname = await _saveNickname(nickname);
      if (!_isTransientRequestCurrent(owner, request) ||
          !_ownsDraft(draftOwner)) {
        return false;
      }
      // A same-account refresh started before this write can still return
      // the old profile or an error. The acknowledged write supersedes it.
      _invalidateSessionResolutions(draftOwner);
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
      if (!_ownsDraft(draftOwner)) return false;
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
      if (!_disposed &&
          _submittingOwner == owner &&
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
      if (!_disposed &&
          _submittingOwner == owner &&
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
    final draftOwner = state.session.userId;
    if (!_ownsDraft(draftOwner)) return false;
    if (!_isTransientRequestCurrent(owner, request) ||
        state.session.status != AuthStatus.signedInIncomplete ||
        state.session.userId == null) {
      return false;
    }
    final profile = ref.read(onboardingControllerProvider);
    if (profile.dailyPlan == null) {
      state = state.copyWith(persistenceFailed: true);
      _setTransientError(
        message: 'Bản nháp thiết lập không còn. Hãy bắt đầu lại.',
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
        message: 'Hãy chọn tên hiển thị trước khi lưu kế hoạch.',
        scope: scope,
        owner: owner,
        request: request,
      );
      return false;
    }
    try {
      var nickname = state.session.nickname;
      if (!NicknameValidator.isValid(nickname)) {
        nickname = await _saveNickname(nicknameDraft);
        if (!_isTransientRequestCurrent(owner, request) ||
            !_ownsDraft(draftOwner)) {
          return false;
        }
        state = state.copyWith(
          session: state.session.copyWith(nickname: nickname),
        );
      }
      await ref
          .read(onboardingPersistenceGatewayProvider)
          .completeOnboarding(profile);
      if (!_isTransientRequestCurrent(owner, request) ||
          !_ownsDraft(draftOwner)) {
        return false;
      }
      // A same-account refresh started before this write can still return
      // the old profile or an error. The acknowledged write supersedes it.
      _invalidateSessionResolutions(draftOwner);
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
      if (!_ownsDraft(draftOwner)) return false;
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
    if (state.isResending ||
        state.isSubmitting ||
        state.session.status != AuthStatus.signedOut ||
        state.resendSecondsRemaining > 0) {
      return false;
    }
    final email = state.session.pendingEmail;
    if (email == null) return false;
    final (owner, request) = _startTransientRequest(operationOwner);
    _resendingOwner = owner;
    state = state.copyWith(isResending: true, clearError: true);
    try {
      await _auth.resendSignupOtp(email: email);
      if (_disposed ||
          _auth.currentSession != null ||
          state.session.pendingEmail != email) {
        return false;
      }
      if (_isTransientRequestCurrent(owner, request)) _startCooldown();
      return true;
    } catch (error) {
      if (_disposed ||
          _auth.currentSession != null ||
          state.session.pendingEmail != email) {
        return false;
      }
      _setTransientError(
        message: SafeErrorMapper.auth(error).message,
        scope: AuthTransientScope.otp,
        owner: owner,
        request: request,
      );
      return false;
    } finally {
      if (!_disposed &&
          _resendingOwner == owner &&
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
    if (state.session.isSignedIn) {
      if (state.session.pendingEmail != null) {
        state = state.copyWith(
          session: state.session.copyWith(clearPendingEmail: true),
          persistenceFailed: false,
          clearError: true,
        );
      }
      return;
    }
    // A deferred OTP route cleanup can follow an SDK sign-in. Clear the
    // previous email without invalidating that account's ongoing profile read.
    if (_pendingProfileLookup == _sessionResolutionGeneration &&
        _latestSessionUserId != null &&
        _auth.currentSession?.userId == _latestSessionUserId) {
      state = state.copyWith(session: const AuthSessionState.bootstrapping());
      return;
    }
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
    final session = state.session;
    final generation = _invalidateSessionResolutions();
    _pendingSignOut = generation;
    state = state.copyWith(isSubmitting: true, clearError: true);
    try {
      await _auth.signOut();
      // An acknowledgement for A must not reset B (or a new login of A).
      if (_disposed) return false;
      if (_auth.currentSession != null) return false;
      // The event stream already cleared the old owner. Preserve any new
      // guest draft created before this acknowledgement arrived.
      if (_pendingSignOut != generation) return true;
      _invalidateSessionResolutions();
      _stopCooldown();
      _discardOwnedDraft();
      state = const AuthViewState(
        session: AuthSessionState(status: AuthStatus.signedOut),
      );
      return true;
    } catch (error) {
      if (_disposed ||
          generation != _sessionResolutionGeneration ||
          !identical(state.session, session)) {
        return false;
      }
      if (session.userId != null &&
          _auth.currentSession?.userId == session.userId) {
        _latestSessionUserId = session.userId;
      }
      state = state.copyWith(
        isSubmitting: false,
        errorMessage: SafeErrorMapper.auth(error).message,
      );
      return false;
    } finally {
      // A refresh may replace the session object without ending the operation.
      // A change of owner clears the ticket, so a late reply cannot unlock B.
      if (!_disposed && _pendingSignOut == generation) {
        _pendingSignOut = null;
        if (state.isSubmitting) state = state.copyWith(isSubmitting: false);
      }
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
      userId == _latestSessionUserId &&
      _auth.currentSession?.userId == userId;

  void _setSignedOut() {
    if (_draftOwner != null) {
      _discardOwnedDraft();
      _invalidateSessionResolutions();
      _stopCooldown();
      state = const AuthViewState(
        session: AuthSessionState(status: AuthStatus.signedOut),
      );
      return;
    }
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
