import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/router/app_routes.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../core/widgets/noura_buttons.dart';
import '../application/auth_controller.dart';

class OtpVerificationPage extends ConsumerStatefulWidget {
  const OtpVerificationPage({super.key});

  @override
  ConsumerState<OtpVerificationPage> createState() =>
      _OtpVerificationPageState();
}

class _OtpVerificationPageState extends ConsumerState<OtpVerificationPage> {
  final _otpController = TextEditingController();
  late final AuthController _authController;
  late final int _operationOwner;
  String? _localError;

  @override
  void initState() {
    super.initState();
    _authController = ref.read(authControllerProvider.notifier);
    _operationOwner = _authController.openTransientScope(
      AuthTransientScope.otp,
    );
  }

  @override
  void dispose() {
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => _authController.closeTransientScope(_operationOwner),
    );
    _otpController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final auth = ref.watch(authControllerProvider);
    final pageError = auth.errorFor(AuthTransientScope.otp, _operationOwner);
    final email = auth.session.pendingEmail ?? '';
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;
    return PopScope<void>(
      onPopInvokedWithResult: (didPop, result) {
        if (didPop) {
          _scheduleOtpDepartureCleanup();
        } else {
          _scheduleFallbackBack();
        }
      },
      child: Scaffold(
        appBar: AppBar(
          leading: IconButton(
            tooltip: 'Back to Sign Up',
            onPressed: auth.isSubmitting ? null : _backToSignUp,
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
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'Check your email',
                  style: Theme.of(context).textTheme.displaySmall,
                ),
                const SizedBox(height: AppSpacing.xs),
                Text('Enter the six-digit code sent to ${_maskEmail(email)}.'),
                const SizedBox(height: AppSpacing.xl),
                TextField(
                  key: const Key('otp-code'),
                  controller: _otpController,
                  autofocus: true,
                  enabled: !auth.isSubmitting,
                  keyboardType: TextInputType.number,
                  textInputAction: TextInputAction.done,
                  autofillHints: const [AutofillHints.oneTimeCode],
                  inputFormatters: [
                    FilteringTextInputFormatter.digitsOnly,
                    LengthLimitingTextInputFormatter(6),
                  ],
                  maxLength: 6,
                  textAlign: TextAlign.center,
                  style: Theme.of(
                    context,
                  ).textTheme.headlineMedium?.copyWith(letterSpacing: 12),
                  decoration: const InputDecoration(
                    labelText: 'Six-digit confirmation code',
                    counterText: '',
                  ),
                  onSubmitted: (_) => _verify(),
                ),
                if (_localError != null || pageError != null) ...[
                  const SizedBox(height: AppSpacing.sm),
                  Text(
                    _localError ?? pageError!,
                    key: const Key('otp-error'),
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
                ],
                const SizedBox(height: AppSpacing.lg),
                NouraPrimaryButton(
                  label: auth.persistenceFailed
                      ? 'Retry saving plan'
                      : 'Verify',
                  onPressed: auth.isSubmitting
                      ? null
                      : auth.persistenceFailed
                      ? _retryPersistence
                      : _verify,
                ),
                if (auth.isSubmitting) ...[
                  const SizedBox(height: AppSpacing.sm),
                  const Center(child: CircularProgressIndicator()),
                ],
                const SizedBox(height: AppSpacing.sm),
                TextButton(
                  onPressed: auth.isResending || auth.resendSecondsRemaining > 0
                      ? null
                      : _resend,
                  child: Text(
                    auth.resendSecondsRemaining > 0
                        ? 'Resend code in ${auth.resendSecondsRemaining}s'
                        : auth.isResending
                        ? 'Sending…'
                        : 'Resend code',
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _verify() async {
    if (_otpController.text.length != 6) {
      setState(() => _localError = 'Enter all six digits.');
      return;
    }
    setState(() => _localError = null);
    final success = await ref
        .read(authControllerProvider.notifier)
        .verifyOtp(_otpController.text, operationOwner: _operationOwner);
    if (!mounted) return;
    if (success) {
      _otpController.clear();
      context.goNamed(AppRoutes.todayName);
    } else if (!ref.read(authControllerProvider).persistenceFailed) {
      _otpController.clear();
    }
  }

  Future<void> _retryPersistence() async {
    final success = await ref
        .read(authControllerProvider.notifier)
        .retryPersistence(operationOwner: _operationOwner);
    if (mounted && success) context.goNamed(AppRoutes.todayName);
  }

  Future<void> _resend() async {
    final sent = await ref
        .read(authControllerProvider.notifier)
        .resendOtp(operationOwner: _operationOwner);
    if (mounted && sent) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('A new confirmation code was requested.')),
      );
    }
  }

  void _backToSignUp() {
    context.goNamed(AppRoutes.signUpName);
    _leaveOtpFlow();
  }

  void _leaveOtpFlow() {
    _authController.clearTransientScope(_operationOwner);
    _authController.clearPendingSignup();
  }

  void _scheduleOtpDepartureCleanup() {
    WidgetsBinding.instance.addPostFrameCallback((_) => _leaveOtpFlow());
  }

  void _scheduleFallbackBack() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _backToSignUp();
    });
  }

  String _maskEmail(String email) {
    final parts = email.split('@');
    if (parts.length != 2 || parts.first.isEmpty) return 'your email address';
    final local = parts.first;
    final visible = local.length == 1 ? local : local.substring(0, 1);
    return '$visible***@${parts.last}';
  }
}
