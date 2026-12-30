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
import '../../../core/widgets/noura_wrap_text.dart';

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
    final verified = auth.session.isSignedIn;
    final busy = auth.isSubmitting || auth.isResending;
    return PopScope<void>(
      // Keep the original root signup route after an invalid code or
      // resend failure. Recovery and confirmed sessions have a different
      // destination even when no previous route is on the stack.
      canPop:
          !busy &&
          (context.canPop() || (!verified && !auth.session.recoveringEmail)),
      onPopInvokedWithResult: (didPop, result) {
        if (busy) return;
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
            tooltip: verified
                ? 'Quay lại kế hoạch'
                : auth.session.recoveringEmail
                ? 'Quay lại đăng nhập'
                : 'Quay lại đăng ký',
            onPressed: busy ? null : _goBack,
            icon: const Icon(Icons.arrow_back_rounded),
          ),
        ),
        mascotAsset: NouraMascotAssets.curious,
        mascotLabel: 'NOURA giúp bạn xác nhận email',
        sceneVariant: NouraSceneVariant.auth,
        title: verified ? 'Đã xác nhận email' : 'Kiểm tra email',
        subtitle: verified
            ? 'Lưu kế hoạch để tiếp tục.'
            : 'Nhập mã 6 số gửi đến ${_maskEmail(email)}.',
        cardKey: const Key('otp-content-card'),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (!verified)
              TextField(
                key: const Key('otp-code'),
                controller: _otpController,
                autofocus: true,
                enabled: !busy,
                keyboardType: TextInputType.number,
                textInputAction: TextInputAction.done,
                autofillHints: const [AutofillHints.oneTimeCode],
                inputFormatters: [
                  FilteringTextInputFormatter.digitsOnly,
                  LengthLimitingTextInputFormatter(6),
                ],
                maxLength: 6,
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.headlineMedium?.copyWith(
                  letterSpacing: MediaQuery.textScalerOf(context).scale(14) > 19
                      ? 1
                      : 5,
                ),
                decoration: const InputDecoration(
                  labelText: 'Mã xác nhận',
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
              label: verified ? 'Thử lưu lại kế hoạch' : 'Xác nhận',
              onPressed: busy
                  ? null
                  : verified
                  ? _retryPersistence
                  : _verify,
              isLoading: auth.isSubmitting,
            ),
            const SizedBox(height: AppSpacing.sm),
            if (!verified)
              TextButton(
                onPressed: busy || auth.resendSecondsRemaining > 0
                    ? null
                    : _resend,
                child: NouraWrapText(
                  auth.resendSecondsRemaining > 0
                      ? 'Gửi lại mã sau ${auth.resendSecondsRemaining} giây'
                      : auth.isResending
                      ? 'Đang gửi…'
                      : 'Gửi lại mã',
                ),
              ),
            const SizedBox(height: AppSpacing.lg),
            if (!verified) const _SecurityNote(),
          ],
        ),
      ),
    );
  }

  Future<void> _verify() async {
    final auth = ref.read(authControllerProvider);
    if (auth.isSubmitting || auth.isResending || auth.session.isSignedIn) {
      return;
    }
    if (_otpController.text.length != 6) {
      setState(() => _localError = 'Hãy nhập đủ 6 chữ số.');
      return;
    }
    setState(() => _localError = null);
    final success = await ref
        .read(authControllerProvider.notifier)
        .verifyOtp(_otpController.text, operationOwner: _operationOwner);
    if (!mounted) return;
    _otpController.clear();
    if (success &&
        ref.read(authControllerProvider).session.onboardingComplete) {
      context.goNamed(AppRoutes.todayName);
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
        const SnackBar(content: NouraWrapText('Đã yêu cầu mã xác nhận mới.')),
      );
    }
  }

  void _goBack() {
    final auth = ref.read(authControllerProvider);
    if (auth.isSubmitting || auth.isResending) return;
    final target = auth.session.isSignedIn
        ? AppRoutes.planName
        : auth.session.recoveringEmail
        ? AppRoutes.signInName
        : AppRoutes.signUpName;
    _leaveOtpFlow();
    context.goNamed(target);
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
      if (mounted) _goBack();
    });
  }

  String _maskEmail(String email) {
    final parts = email.split('@');
    if (parts.length != 2 || parts.first.isEmpty) return 'email của bạn';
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
      color: Theme.of(context).colorScheme.surface,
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
            child: NouraWrapText(
              'Mã này giúp xác nhận bạn là chủ địa chỉ email.',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ),
        ],
      ),
    ),
  );
}
