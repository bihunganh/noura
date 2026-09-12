import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/router/app_routes.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../core/widgets/noura_branded_page.dart';
import '../../../core/widgets/noura_buttons.dart';
import '../../../core/widgets/noura_inline_message.dart';
import '../../../core/widgets/noura_mascot_stage.dart';
import '../../../core/widgets/noura_scene_background.dart';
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
    return PopScope<void>(
      onPopInvokedWithResult: (didPop, result) {
        if (didPop) {
          _scheduleOtpDepartureCleanup();
        } else {
          _scheduleFallbackBack();
        }
      },
      child: NouraBrandedPage(
        header: Align(
          alignment: Alignment.centerLeft,
          child: IconButton(
            tooltip: 'Back to Sign Up',
            onPressed: auth.isSubmitting ? null : _backToSignUp,
            icon: const Icon(Icons.arrow_back_rounded),
          ),
        ),
        mascotAsset: NouraMascotAssets.curious,
        mascotLabel: 'NOURA helps you verify your email',
        mascotHeight: 240,
        compactMascotHeight: 140,
        mascotMaxWidth: 320,
        mascotPlacement: NouraMascotPlacement.fullBodyLeading,
        mascotAlignment: const Alignment(-1, 0.35),
        sceneVariant: NouraSceneVariant.auth,
        backgroundAsset: NouraBackgroundAssets.otp,
        cardOverlap: 52,
        collapseMascotForKeyboard: true,
        cardKey: const Key('otp-content-card'),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Check your email',
              style: Theme.of(context).textTheme.displaySmall,
            ),
            const SizedBox(height: AppSpacing.xs),
            Text('Enter the six-digit code sent to ${_maskEmail(email)}.'),
            const SizedBox(height: AppSpacing.md),
            const _SecurityNote(),
            const SizedBox(height: AppSpacing.lg),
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
              NouraInlineMessage(
                key: const Key('otp-error'),
                message: _localError ?? pageError!,
                tone: NouraMessageTone.error,
              ),
            ],
            const SizedBox(height: AppSpacing.lg),
            NouraPrimaryButton(
              label: auth.persistenceFailed ? 'Retry saving plan' : 'Verify',
              onPressed: auth.isSubmitting
                  ? null
                  : auth.persistenceFailed
                  ? _retryPersistence
                  : _verify,
              isLoading: auth.isSubmitting,
            ),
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

class _SecurityNote extends StatelessWidget {
  const _SecurityNote();

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      color: Theme.of(context).colorScheme.secondaryContainer,
      borderRadius: BorderRadius.circular(AppRadii.control),
    ),
    child: Padding(
      padding: const EdgeInsets.all(AppSpacing.sm),
      child: Row(
        children: [
          Icon(
            Icons.shield_outlined,
            color: Theme.of(context).colorScheme.secondary,
          ),
          const SizedBox(width: AppSpacing.sm),
          Expanded(
            child: Text(
              'This code confirms that the email address belongs to you.',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ),
        ],
      ),
    ),
  );
}
