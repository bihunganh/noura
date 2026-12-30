import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/router/app_routes.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../core/widgets/noura_branded_page.dart';
import '../../../core/widgets/noura_buttons.dart';
import '../../../core/widgets/noura_inline_message.dart';
import '../../../core/widgets/noura_mascot_stage.dart';
import '../../../core/widgets/noura_scene_background.dart';
import '../../auth/application/auth_controller.dart';
import '../../auth/data/social_auth.dart';
import '../../auth/domain/auth_models.dart';
import '../../profile/application/nickname_draft_controller.dart';
import '../../profile/domain/nickname_validator.dart';
import '../application/onboarding_controller.dart';
import '../domain/onboarding_profile.dart';
import '../../../core/widgets/noura_wrap_text.dart';

class EmailSignUpPage extends StatelessWidget {
  const EmailSignUpPage({super.key});

  @override
  Widget build(BuildContext context) {
    return const _EmailAuthForm(isSignUp: true);
  }
}

class EmailSignInPage extends StatelessWidget {
  const EmailSignInPage({super.key});

  @override
  Widget build(BuildContext context) {
    return const _EmailAuthForm(isSignUp: false);
  }
}

class _EmailAuthForm extends ConsumerStatefulWidget {
  const _EmailAuthForm({required this.isSignUp});

  final bool isSignUp;

  @override
  ConsumerState<_EmailAuthForm> createState() => _EmailAuthFormState();
}

class _EmailAuthFormState extends ConsumerState<_EmailAuthForm>
    with WidgetsBindingObserver {
  final _formKey = GlobalKey<FormState>();
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();
  final _confirmPasswordController = TextEditingController();
  final _passwordFocusNode = FocusNode(debugLabel: 'auth-password');
  late final AuthController _authController;
  late final int _operationOwner;
  bool _passwordIsVisible = false;
  bool _retryAfterLoad = false;

  AuthTransientScope get _errorScope =>
      widget.isSignUp ? AuthTransientScope.signUp : AuthTransientScope.signIn;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _authController = ref.read(authControllerProvider.notifier);
    _operationOwner = _authController.openTransientScope(_errorScope);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _retryAfterLoad = false;
    if (state != AppLifecycleState.resumed || !_canRefreshSocial) return;
    if (ref.read(socialAccountsProvider).isLoading) {
      // A request started offline may fail after we resume. Coalesce resumes.
      _retryAfterLoad = true;
    } else {
      _retrySocial();
    }
  }

  bool get _canRefreshSocial {
    if (!mounted || ModalRoute.of(context)?.isCurrent != true) return false;
    final auth = ref.read(authControllerProvider);
    return !auth.isSubmitting &&
        !auth.isResending &&
        ref.read(socialAuthProvider) != null;
  }

  void _retrySocial() {
    if (!_canRefreshSocial) return;
    final accounts = ref.read(socialAccountsProvider);
    if (!accounts.isLoading && accounts.hasError) {
      ref.invalidate(socialAccountsProvider);
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => _authController.closeTransientScope(_operationOwner),
    );
    _emailController.dispose();
    _passwordController.dispose();
    _confirmPasswordController.dispose();
    _passwordFocusNode.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isSignUp = widget.isSignUp;
    final auth = ref.watch(authControllerProvider);
    final settings = ref.watch(socialAccountsProvider);
    ref.listen(socialAccountsProvider, (_, next) {
      if (!_retryAfterLoad || next.isLoading) return;
      _retryAfterLoad = false;
      if (next.hasError) scheduleMicrotask(_retrySocial);
    });
    final accounts = settings.asData?.value ?? const <SocialAccount>{};
    final pageError = auth.errorFor(_errorScope, _operationOwner);
    return PopScope<void>(
      canPop: context.canPop(),
      onPopInvokedWithResult: (didPop, result) {
        if (didPop) {
          _scheduleTransientCleanup();
        } else {
          _scheduleFallbackBack();
        }
      },
      child: NouraBrandedPage(
        header: Align(
          alignment: Alignment.centerLeft,
          child: IconButton(
            key: const Key('auth-back'),
            onPressed: _goBack,
            tooltip: 'Quay lại',
            icon: const Icon(Icons.arrow_back_rounded),
          ),
        ),
        mascotAsset: NouraMascotAssets.encouraging,
        mascotLabel: isSignUp
            ? 'NOURA nhắc bạn lưu kế hoạch'
            : 'NOURA chào mừng bạn trở lại',
        sceneVariant: NouraSceneVariant.auth,
        title: accounts.isNotEmpty
            ? (isSignUp ? 'Lưu kế hoạch' : 'Chào bạn!')
            : (isSignUp ? 'Lưu kế hoạch của bạn' : 'Chào mừng bạn trở lại'),
        subtitle: accounts.isNotEmpty
            ? (isSignUp ? 'Chọn cách tạo tài khoản.' : 'Chọn cách đăng nhập.')
            : isSignUp
            ? 'Đồng bộ kế hoạch và tiến trình.'
            : 'Đăng nhập để xem kế hoạch đã lưu.',
        cardKey: Key(
          isSignUp ? 'sign-up-content-card' : 'sign-in-content-card',
        ),
        child: Form(
          key: _formKey,
          autovalidateMode: AutovalidateMode.onUserInteractionIfError,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (settings.hasError && !settings.isLoading) ...[
                const NouraInlineMessage(
                  tone: NouraMessageTone.warning,
                  message:
                      'Chưa tải được tùy chọn Google và Facebook. Bạn vẫn có thể dùng email.',
                ),
                TextButton(
                  key: const Key('auth-retry-social'),
                  onPressed: auth.isSubmitting || auth.isResending
                      ? null
                      : _retrySocial,
                  child: const Text('Thử lại', textAlign: TextAlign.center),
                ),
              ],
              if (accounts.isNotEmpty) ...[
                for (final account in accounts) ...[
                  OutlinedButton(
                    key: Key('auth-${account.name}'),
                    style: OutlinedButton.styleFrom(
                      minimumSize: const Size(0, 52),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 6,
                      ),
                    ),
                    onPressed: auth.isSubmitting || auth.isResending
                        ? null
                        : () {
                            FocusScope.of(context).unfocus();
                            _authController.openSocialAccount(
                              account,
                              operationOwner: _operationOwner,
                            );
                          },
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        if (account == SocialAccount.facebook)
                          Icon(
                            Icons.facebook,
                            size: 25,
                            color:
                                Theme.of(context).brightness == Brightness.dark
                                ? const Color(0xff8cbcff)
                                : const Color(0xff0866ff),
                          )
                        else
                          Image.asset(
                            'assets/overlays/google_signin_light.png',
                            width: 40,
                            height: 40,
                            excludeFromSemantics: true,
                          ),
                        const SizedBox(width: 10),
                        Flexible(
                          child: NouraWrapText(
                            'Tiếp tục với ${account.label}',
                            textAlign: TextAlign.center,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: AppSpacing.xs),
                ],
                LayoutBuilder(
                  builder: (context, constraints) => Row(
                    key: const Key('auth-email-divider'),
                    children: [
                      const Expanded(child: Divider()),
                      ConstrainedBox(
                        constraints: BoxConstraints(
                          maxWidth: constraints.maxWidth * .8,
                        ),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 12),
                          child: NouraWrapText(
                            'Hoặc dùng email',
                            key: const Key('auth-email-divider-label'),
                            textAlign: TextAlign.center,
                            style: Theme.of(context).textTheme.bodyMedium,
                          ),
                        ),
                      ),
                      const Expanded(child: Divider()),
                    ],
                  ),
                ),
                const SizedBox(height: AppSpacing.md),
              ],
              TextFormField(
                key: const Key('auth-email'),
                controller: _emailController,
                onChanged: isSignUp
                    ? null
                    : (value) {
                        final session = ref
                            .read(authControllerProvider)
                            .session;
                        if (session.recoveringEmail &&
                            session.pendingEmail?.toLowerCase() !=
                                value.trim().toLowerCase()) {
                          _authController.clearPendingSignup();
                        }
                      },
                enabled: !auth.isSubmitting,
                decoration: const InputDecoration(
                  labelText: 'Email',
                  errorMaxLines: 4,
                  prefixIcon: Icon(Icons.mail_outline_rounded),
                ),
                keyboardType: TextInputType.emailAddress,
                textInputAction: TextInputAction.next,
                autofillHints: const [AutofillHints.email],
                validator: _validateEmail,
              ),
              const SizedBox(height: AppSpacing.md),
              TextFormField(
                key: const Key('auth-password'),
                controller: _passwordController,
                focusNode: _passwordFocusNode,
                enabled: !auth.isSubmitting,
                decoration: InputDecoration(
                  labelText: 'Mật khẩu',
                  helperText: isSignUp ? 'Ít nhất 8 ký tự' : null,
                  errorMaxLines: 4,
                  prefixIcon: const Icon(Icons.lock_outline_rounded),
                  suffixIcon: IconButton(
                    onPressed: auth.isSubmitting
                        ? null
                        : () => setState(
                            () => _passwordIsVisible = !_passwordIsVisible,
                          ),
                    tooltip: _passwordIsVisible
                        ? 'Ẩn mật khẩu'
                        : 'Hiện mật khẩu',
                    icon: Icon(
                      _passwordIsVisible
                          ? Icons.visibility_off_rounded
                          : Icons.visibility_rounded,
                    ),
                  ),
                ),
                obscureText: !_passwordIsVisible,
                textInputAction: isSignUp
                    ? TextInputAction.next
                    : TextInputAction.done,
                autofillHints: [
                  isSignUp ? AutofillHints.newPassword : AutofillHints.password,
                ],
                validator: _validatePassword,
                onFieldSubmitted: isSignUp ? null : (_) => _submit(),
              ),
              if (isSignUp) ...[
                const SizedBox(height: AppSpacing.sm),
                TextFormField(
                  key: const Key('auth-confirm-password'),
                  controller: _confirmPasswordController,
                  enabled: !auth.isSubmitting,
                  decoration: const InputDecoration(
                    labelText: 'Nhập lại mật khẩu',
                    errorMaxLines: 4,
                    prefixIcon: Icon(Icons.verified_user_outlined),
                  ),
                  obscureText: !_passwordIsVisible,
                  textInputAction: TextInputAction.done,
                  autofillHints: const [AutofillHints.newPassword],
                  validator: (value) {
                    if (value != _passwordController.text) {
                      return 'Mật khẩu nhập lại chưa khớp.';
                    }
                    return null;
                  },
                  onFieldSubmitted: (_) => _submit(),
                ),
              ],
              const SizedBox(height: AppSpacing.lg),
              if (pageError != null) ...[
                NouraInlineMessage(
                  key: const Key('auth-error'),
                  message: pageError,
                  tone: NouraMessageTone.error,
                ),
                const SizedBox(height: AppSpacing.sm),
              ],
              NouraPrimaryButton(
                label: isSignUp ? 'Tạo tài khoản' : 'Đăng nhập',
                onPressed: auth.isSubmitting ? null : _submit,
                isLoading: auth.isSubmitting,
              ),
              if (!isSignUp && auth.session.pendingEmail != null) ...[
                const SizedBox(height: AppSpacing.sm),
                OutlinedButton(
                  onPressed: auth.isSubmitting
                      ? null
                      : () => context.goNamed(AppRoutes.otpName),
                  child: const NouraWrapText('Nhập mã xác nhận'),
                ),
              ],
              const SizedBox(height: AppSpacing.sm),
              TextButton(
                onPressed: () =>
                    isSignUp ? _openSignIn() : _startAccountCreation(),
                child: NouraWrapText(
                  isSignUp ? 'Đã có tài khoản? Đăng nhập' : 'Tạo tài khoản',
                  textAlign: TextAlign.center,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  String? _validateEmail(String? input) {
    final value = input?.trim() ?? '';
    if (value.isEmpty) return 'Hãy nhập email.';
    if (!RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(value)) {
      return 'Hãy nhập địa chỉ email hợp lệ.';
    }
    return null;
  }

  String? _validatePassword(String? value) {
    if (value == null || value.length < 8) {
      return 'Mật khẩu phải có ít nhất 8 ký tự.';
    }
    return null;
  }

  Future<void> _submit() async {
    if (ref.read(authControllerProvider).isSubmitting) return;
    if (!(_formKey.currentState?.validate() ?? false)) return;
    final email = _emailController.text.trim();
    final password = _passwordController.text;
    final controller = ref.read(authControllerProvider.notifier);
    final success = widget.isSignUp
        ? await controller.signUp(
            email: email,
            password: password,
            operationOwner: _operationOwner,
          )
        : await controller.signIn(
            email: email,
            password: password,
            operationOwner: _operationOwner,
          );
    if (!mounted) return;
    _passwordController.clear();
    _confirmPasswordController.clear();
    if (!success) {
      if (!widget.isSignUp) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _passwordFocusNode.requestFocus();
        });
      }
      return;
    }
    if (!widget.isSignUp) {
      final status = ref.read(authControllerProvider).session.status;
      if (status == AuthStatus.signedInIncomplete) {
        final nickname = ref.read(authControllerProvider).session.nickname;
        final draft = ref.read(nicknameDraftControllerProvider);
        context.goNamed(
          NicknameValidator.isValid(nickname) ||
                  NicknameValidator.isValid(draft)
              ? AppRoutes.goalName
              : AppRoutes.onboardingNicknameName,
        );
      } else if (status == AuthStatus.signedInNeedsNickname) {
        context.goNamed(AppRoutes.nicknameName);
      } else if (status == AuthStatus.signedInComplete) {
        context.goNamed(AppRoutes.todayName);
      }
      return;
    }
    if (widget.isSignUp &&
        ref.read(authControllerProvider).session.pendingEmail != null) {
      context.goNamed(AppRoutes.otpName);
    }
  }

  void _startAccountCreation() {
    ref.read(onboardingControllerProvider.notifier).reset();
    ref.read(nicknameDraftControllerProvider.notifier).reset();
    ref
        .read(authControllerProvider.notifier)
        .clearTransientScope(_operationOwner);
    ref.read(authControllerProvider.notifier).clearPendingSignup();
    context.pushNamed(AppRoutes.onboardingNicknameName);
  }

  void _openSignIn() {
    ref
        .read(authControllerProvider.notifier)
        .clearTransientScope(_operationOwner);
    context.pushNamed(AppRoutes.signInName);
  }

  void _goBack() {
    if (context.canPop()) {
      context.pop();
      _authController.clearTransientScope(_operationOwner);
      return;
    }
    if (!widget.isSignUp) {
      context.goNamed(AppRoutes.welcomeName);
      _authController.clearTransientScope(_operationOwner);
      return;
    }
    final profile = ref.read(onboardingControllerProvider);
    context.go(_onboardingResumePath(profile));
    _authController.clearTransientScope(_operationOwner);
  }

  void _scheduleTransientCleanup() {
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => _authController.clearTransientScope(_operationOwner),
    );
  }

  void _scheduleFallbackBack() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _goBack();
    });
  }

  String _onboardingResumePath(OnboardingProfile profile) {
    if (!NicknameValidator.isValid(ref.read(nicknameDraftControllerProvider))) {
      return AppRoutes.onboardingNicknamePath;
    }
    if (profile.dailyPlan != null) return AppRoutes.planPath;
    return switch (profile.earliestIncompleteStep) {
      OnboardingStep.goal => AppRoutes.goalPath,
      OnboardingStep.body => AppRoutes.bodyPath,
      OnboardingStep.activity || OnboardingStep.plan => AppRoutes.activityPath,
    };
  }
}
