import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/router/app_routes.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../core/widgets/noura_buttons.dart';
import '../../../core/widgets/noura_inline_message.dart';
import '../../../core/widgets/noura_branded_page.dart';
import '../../../core/widgets/noura_mascot_stage.dart';
import '../../../core/widgets/noura_scene_background.dart';
import '../../auth/application/auth_controller.dart';
import '../application/nickname_draft_controller.dart';
import '../domain/nickname_validator.dart';
import '../../../core/widgets/noura_wrap_text.dart';

enum NicknameSetupMode { onboardingDraft, legacyAccount }

class NicknameSetupPage extends ConsumerStatefulWidget {
  const NicknameSetupPage({required this.mode, super.key});

  final NicknameSetupMode mode;

  @override
  ConsumerState<NicknameSetupPage> createState() => _NicknameSetupPageState();
}

class _NicknameSetupPageState extends ConsumerState<NicknameSetupPage> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _nicknameController;
  AuthController? _authController;
  int? _operationOwner;
  bool _isLeaving = false;

  bool get _isDraft => widget.mode == NicknameSetupMode.onboardingDraft;

  @override
  void initState() {
    super.initState();
    final draft = ref.read(nicknameDraftControllerProvider);
    if (_isDraft) {
      _nicknameController = TextEditingController(text: draft);
      return;
    }
    _authController = ref.read(authControllerProvider.notifier);
    _operationOwner = _authController!.openTransientScope(
      AuthTransientScope.nickname,
    );
    final savedNickname = ref.read(authControllerProvider).session.nickname;
    _nicknameController = TextEditingController(text: savedNickname ?? draft);
  }

  @override
  void dispose() {
    final owner = _operationOwner;
    if (owner != null) {
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => _authController?.closeTransientScope(owner),
      );
    }
    _nicknameController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final auth = ref.watch(authControllerProvider);
    final owner = _operationOwner;
    final pageError = owner == null
        ? null
        : auth.errorFor(AuthTransientScope.nickname, owner);
    final isBusy = auth.isSubmitting;

    return PopScope<void>(
      canPop:
          _isDraft &&
          !auth.session.isSignedIn &&
          context.canPop() &&
          !isBusy &&
          !_isLeaving,
      onPopInvokedWithResult: (didPop, result) {
        if (!didPop && !isBusy && !_isLeaving) _goBack();
      },
      child: NouraBrandedPage(
        mascotAsset: NouraMascotAssets.thumbsUp,
        mascotLabel: 'NOURA giơ ngón tay cái khích lệ bạn',
        title: 'Bạn muốn được gọi là gì?',
        titleKey: const Key('nickname-title'),
        sceneVariant: NouraSceneVariant.auth,
        header: Align(
          alignment: Alignment.centerLeft,
          child: _isDraft
              ? DecoratedBox(
                  decoration: BoxDecoration(
                    color: AppColors.of(context).surfacePrimary.withAlpha(217),
                    shape: BoxShape.circle,
                  ),
                  child: SizedBox.square(
                    dimension: AppSizes.touchTarget,
                    child: IconButton(
                      key: const Key('nickname-back'),
                      onPressed: isBusy || _isLeaving ? null : _goBack,
                      tooltip: 'Quay lại',
                      color: AppColors.of(context).primary,
                      icon: const Icon(Icons.arrow_back_rounded),
                    ),
                  ),
                )
              : TextButton(
                  key: const Key('nickname-sign-out'),
                  onPressed: isBusy || _isLeaving ? null : _goBack,
                  child: const NouraWrapText('Đăng xuất'),
                ),
        ),
        cardKey: const Key('nickname-content-card'),
        child: Form(
          key: _formKey,
          autovalidateMode: AutovalidateMode.onUserInteractionIfError,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextFormField(
                key: const Key('nickname-input'),
                controller: _nicknameController,
                enabled: !isBusy && !_isLeaving,
                keyboardType: TextInputType.name,
                textCapitalization: TextCapitalization.words,
                textInputAction: TextInputAction.done,
                autofillHints: const [AutofillHints.nickname],
                decoration: const InputDecoration(
                  labelText: 'Tên hiển thị',
                  prefixIcon: Icon(Icons.person_outline_rounded),
                  hintText: 'Ví dụ: Minh Anh',
                  helperText: 'Từ 2 đến 24 ký tự',
                  helperMaxLines: 3,
                  errorMaxLines: 5,
                ),
                validator: NicknameValidator.validate,
                onChanged: _isDraft
                    ? (value) => ref
                          .read(nicknameDraftControllerProvider.notifier)
                          .update(value)
                    : null,
                onFieldSubmitted: (_) => _submit(),
              ),
              if (pageError != null) ...[
                const SizedBox(height: AppSpacing.sm),
                NouraInlineMessage(
                  key: const Key('nickname-save-error'),
                  message: pageError,
                  tone: NouraMessageTone.error,
                ),
              ],

              const SizedBox(height: AppSpacing.lg),
              NouraPrimaryButton(
                key: const Key('nickname-continue'),
                label: 'Tiếp tục',
                isLoading: isBusy,
                onPressed: isBusy || _isLeaving ? null : _submit,
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _submit() async {
    if (_isLeaving || !(_formKey.currentState?.validate() ?? false)) return;
    final nickname = NicknameValidator.normalize(_nicknameController.text);
    if (_isDraft) {
      ref.read(nicknameDraftControllerProvider.notifier).update(nickname);
      setState(() => _isLeaving = true);
      await context.pushNamed(AppRoutes.goalName);
      if (mounted) setState(() => _isLeaving = false);
      return;
    }
    final owner = _operationOwner;
    if (owner == null) return;
    final success = await _authController!.submitNickname(
      nickname,
      operationOwner: owner,
    );
    if (mounted && success) context.goNamed(AppRoutes.todayName);
  }

  Future<void> _goBack() async {
    final auth = ref.read(authControllerProvider);
    if (_isLeaving || auth.isSubmitting) return;
    if (!auth.session.isSignedIn) {
      if (context.canPop()) {
        context.pop();
      } else {
        context.goNamed(AppRoutes.welcomeName);
      }
      return;
    }

    // A signed-in user without a name would be redirected straight back here.
    // Leave only after explicit confirmation and a successful local sign-out.
    final session = auth.session;
    FocusScope.of(context).unfocus();
    setState(() => _isLeaving = true);
    try {
      final leave = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          scrollable: true,
          title: const NouraWrapText('Quay lại đăng nhập?'),
          content: const NouraWrapText(
            'Bạn sẽ đăng xuất khỏi NOURA trên máy này. Thông tin đang nhập sẽ không được lưu.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: const NouraWrapText('Ở lại'),
            ),
            FilledButton(
              key: const Key('nickname-confirm-sign-out'),
              onPressed: () => Navigator.pop(dialogContext, true),
              child: const NouraWrapText('Đăng xuất'),
            ),
          ],
        ),
      );
      if (!mounted ||
          leave != true ||
          !identical(ref.read(authControllerProvider).session, session)) {
        return;
      }
      final success = await ref.read(authControllerProvider.notifier).signOut();
      if (!mounted) return;
      final current = ref.read(authControllerProvider).session;
      if (success && !current.isSignedIn) {
        context.goNamed(AppRoutes.signInName);
      } else if (identical(current, session)) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: NouraWrapText('Chưa đăng xuất được. Vui lòng thử lại.'),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _isLeaving = false);
    }
  }
}
