import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/router/app_routes.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../core/widgets/noura_buttons.dart';
import '../../auth/application/auth_controller.dart';
import '../../auth/domain/auth_models.dart';
import '../application/onboarding_controller.dart';
import '../domain/onboarding_profile.dart';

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

class _EmailAuthFormState extends ConsumerState<_EmailAuthForm> {
  final _formKey = GlobalKey<FormState>();
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();
  final _confirmPasswordController = TextEditingController();
  final _passwordFocusNode = FocusNode(debugLabel: 'auth-password');
  late final AuthController _authController;
  late final int _operationOwner;
  bool _passwordIsVisible = false;

  AuthTransientScope get _errorScope =>
      widget.isSignUp ? AuthTransientScope.signUp : AuthTransientScope.signIn;

  @override
  void initState() {
    super.initState();
    _authController = ref.read(authControllerProvider.notifier);
    _operationOwner = _authController.openTransientScope(_errorScope);
  }

  @override
  void dispose() {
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
    final pageError = auth.errorFor(_errorScope, _operationOwner);
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;
    return PopScope<void>(
      canPop: context.canPop(),
      onPopInvokedWithResult: (didPop, result) {
        if (didPop) {
          _scheduleTransientCleanup();
        } else {
          _scheduleFallbackBack();
        }
      },
      child: Scaffold(
        appBar: AppBar(
          automaticallyImplyLeading: false,
          leading: IconButton(
            key: const Key('auth-back'),
            onPressed: _goBack,
            tooltip: 'Back',
            icon: const Icon(Icons.arrow_back_rounded),
          ),
        ),
        body: SafeArea(
          top: false,
          child: SingleChildScrollView(
            padding: EdgeInsets.fromLTRB(
              AppSpacing.md,
              AppSpacing.lg,
              AppSpacing.md,
              AppSpacing.lg + bottomInset,
            ),
            child: Form(
              key: _formKey,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    isSignUp ? 'Save your plan' : 'Welcome back',
                    style: Theme.of(context).textTheme.displaySmall,
                  ),
                  const SizedBox(height: AppSpacing.xs),
                  Text(
                    isSignUp
                        ? 'Create an account to keep your plan and progress synced.'
                        : 'Sign in with your email to access your saved plan.',
                    style: Theme.of(context).textTheme.bodyMedium,
                  ),
                  const SizedBox(height: AppSpacing.xl),
                  TextFormField(
                    key: const Key('auth-email'),
                    controller: _emailController,
                    enabled: !auth.isSubmitting,
                    decoration: const InputDecoration(labelText: 'Email'),
                    keyboardType: TextInputType.emailAddress,
                    textInputAction: TextInputAction.next,
                    autofillHints: const [AutofillHints.email],
                    validator: _validateEmail,
                  ),
                  const SizedBox(height: AppSpacing.sm),
                  TextFormField(
                    key: const Key('auth-password'),
                    controller: _passwordController,
                    focusNode: _passwordFocusNode,
                    enabled: !auth.isSubmitting,
                    decoration: InputDecoration(
                      labelText: 'Password',
                      suffixIcon: IconButton(
                        onPressed: auth.isSubmitting
                            ? null
                            : () => setState(
                                () => _passwordIsVisible = !_passwordIsVisible,
                              ),
                        tooltip: _passwordIsVisible
                            ? 'Hide password'
                            : 'Show password',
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
                      isSignUp
                          ? AutofillHints.newPassword
                          : AutofillHints.password,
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
                        labelText: 'Confirm password',
                      ),
                      obscureText: !_passwordIsVisible,
                      textInputAction: TextInputAction.done,
                      autofillHints: const [AutofillHints.newPassword],
                      validator: (value) {
                        if (value != _passwordController.text) {
                          return 'Passwords must match.';
                        }
                        return null;
                      },
                      onFieldSubmitted: (_) => _submit(),
                    ),
                  ],
                  const SizedBox(height: AppSpacing.lg),
                  if (pageError != null) ...[
                    Text(
                      pageError,
                      key: const Key('auth-error'),
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.error,
                      ),
                    ),
                    const SizedBox(height: AppSpacing.sm),
                  ],
                  NouraPrimaryButton(
                    label: isSignUp ? 'Create account' : 'Sign in',
                    onPressed: auth.isSubmitting ? null : _submit,
                  ),
                  if (auth.isSubmitting) ...[
                    const SizedBox(height: AppSpacing.sm),
                    const Center(child: CircularProgressIndicator()),
                  ],
                  if (!isSignUp && auth.session.pendingEmail != null) ...[
                    const SizedBox(height: AppSpacing.sm),
                    OutlinedButton(
                      onPressed: auth.isSubmitting
                          ? null
                          : () => context.goNamed(AppRoutes.otpName),
                      child: const Text('Enter confirmation code'),
                    ),
                  ],
                  const SizedBox(height: AppSpacing.sm),
                  TextButton(
                    onPressed: () =>
                        isSignUp ? _openSignIn() : _startAccountCreation(),
                    child: Text(
                      isSignUp
                          ? 'Already have an account? Sign in'
                          : 'Create an account',
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  String? _validateEmail(String? input) {
    final value = input?.trim() ?? '';
    if (value.isEmpty) return 'Email is required.';
    if (!RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(value)) {
      return 'Enter a valid email address.';
    }
    return null;
  }

  String? _validatePassword(String? value) {
    if (value == null || value.length < 8) {
      return 'Password must be at least 8 characters.';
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
        context.goNamed(AppRoutes.goalName);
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
    ref
        .read(authControllerProvider.notifier)
        .clearTransientScope(_operationOwner);
    ref.read(authControllerProvider.notifier).clearPendingSignup();
    context.pushNamed(AppRoutes.goalName);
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
    if (profile.dailyPlan != null) return AppRoutes.planPath;
    return switch (profile.earliestIncompleteStep) {
      OnboardingStep.goal => AppRoutes.goalPath,
      OnboardingStep.body => AppRoutes.bodyPath,
      OnboardingStep.activity || OnboardingStep.plan => AppRoutes.activityPath,
    };
  }
}
