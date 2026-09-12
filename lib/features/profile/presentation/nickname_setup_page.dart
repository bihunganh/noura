import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/router/app_routes.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../core/widgets/noura_buttons.dart';
import '../../../core/widgets/noura_intro_composition.dart';
import '../../../core/widgets/noura_mascot_stage.dart';
import '../../../core/widgets/noura_scene_background.dart';
import '../../auth/application/auth_controller.dart';
import '../application/nickname_draft_controller.dart';
import '../domain/nickname_validator.dart';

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
    final isBusy = !_isDraft && auth.isSubmitting;

    return PopScope<void>(
      canPop: _isDraft && context.canPop() && !_isLeaving,
      onPopInvokedWithResult: (didPop, result) {
        if (!didPop && _isDraft && !_isLeaving) _goBack();
      },
      child: NouraIntroCompositionScaffold(
        backgroundAsset: NouraBackgroundAssets.getStarted,
        composition: NouraIntroComposition.getStarted,
        mascotAsset: NouraMascotAssets.thumbsUp,
        mascotLabel: 'NOURA gives you a thumbs up',
        bubbleLabel: 'Ready when you are!',
        topActionOnLeading: true,
        contentLift: AppSpacing.xxl,
        topAction: _isDraft
            ? DecoratedBox(
                decoration: const BoxDecoration(
                  color: Color(0xD9FFFFFF),
                  shape: BoxShape.circle,
                ),
                child: SizedBox.square(
                  dimension: AppSizes.touchTarget,
                  child: IconButton(
                    key: const Key('nickname-back'),
                    onPressed: _isLeaving ? null : _goBack,
                    tooltip: 'Back',
                    color: AppColors.primary,
                    icon: const Icon(Icons.arrow_back_rounded),
                  ),
                ),
              )
            : TextButton(
                key: const Key('nickname-sign-out'),
                onPressed: isBusy ? null : _signOut,
                child: const Text('Sign out'),
              ),
        card: NouraIntroContentCard(
          key: const Key('nickname-content-card'),
          child: Form(
            key: _formKey,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'What should we call you?',
                  key: const Key('nickname-title'),
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: AppSpacing.xs),
                Text(
                  'This is how NOURA will greet you each day.',
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.bodyLarge?.copyWith(
                    color: AppColors.textSecondary,
                  ),
                ),
                const SizedBox(height: AppSpacing.md),
                TextFormField(
                  key: const Key('nickname-input'),
                  controller: _nicknameController,
                  enabled: !isBusy && !_isLeaving,
                  keyboardType: TextInputType.name,
                  textCapitalization: TextCapitalization.words,
                  textInputAction: TextInputAction.done,
                  autofillHints: const [AutofillHints.nickname],
                  decoration: const InputDecoration(
                    labelText: 'Nickname',
                    hintText: 'Your display name',
                    helperText: '2–24 characters',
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
                  Text(
                    pageError,
                    key: const Key('nickname-save-error'),
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
        separatePrimaryAction: NouraPrimaryButton(
          key: const Key('nickname-continue'),
          label: 'Continue',
          isLoading: isBusy,
          onPressed: isBusy || _isLeaving ? null : _submit,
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

  void _goBack() {
    if (context.canPop()) {
      context.pop();
    } else {
      context.goNamed(AppRoutes.welcomeName);
    }
  }

  Future<void> _signOut() async {
    final success = await _authController!.signOut();
    if (mounted && success) context.goNamed(AppRoutes.welcomeName);
  }
}
