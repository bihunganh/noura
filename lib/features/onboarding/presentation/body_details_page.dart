import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/router/app_routes.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../core/widgets/noura_inline_message.dart';
import '../../../core/widgets/noura_mascot_stage.dart';
import '../../../core/widgets/noura_scene_background.dart';
import '../application/onboarding_controller.dart';
import '../domain/onboarding_profile.dart';
import '../domain/onboarding_validators.dart';
import 'widgets/onboarding_step_scaffold.dart';

class BodyDetailsPage extends ConsumerStatefulWidget {
  const BodyDetailsPage({super.key});

  @override
  ConsumerState<BodyDetailsPage> createState() => _BodyDetailsPageState();
}

class _BodyDetailsPageState extends ConsumerState<BodyDetailsPage> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _ageController;
  late final TextEditingController _heightController;
  late final TextEditingController _currentWeightController;
  late final TextEditingController _targetWeightController;
  EquationSex? _equationSex;
  bool _showSexError = false;

  @override
  void initState() {
    super.initState();
    final profile = ref.read(onboardingControllerProvider);
    _equationSex = profile.equationSex;
    _ageController = TextEditingController(text: _format(profile.age));
    _heightController = TextEditingController(text: _format(profile.heightCm));
    _currentWeightController = TextEditingController(
      text: _format(profile.currentWeightKg),
    );
    _targetWeightController = TextEditingController(
      text: _format(profile.targetWeightKg),
    );
  }

  static String _format(num? value) {
    if (value == null) return '';
    if (value is double && value == value.roundToDouble()) {
      return value.toInt().toString();
    }
    return value.toString();
  }

  @override
  void dispose() {
    _ageController.dispose();
    _heightController.dispose();
    _currentWeightController.dispose();
    _targetWeightController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final profile = ref.watch(onboardingControllerProvider);
    final goal = profile.goalSelection!;
    final targetIsRequired = profile.targetWeightIsRequired;
    final isBodyComposition =
        profile.nutritionFocus == NutritionFocus.muscleAndBodyComposition;
    return Form(
      key: _formKey,
      child: OnboardingStepScaffold(
        step: 2,
        stepLabel: 'Body',
        title: 'Tell us about you',
        subtitle:
            'These inputs are used only for the local energy estimate in this version.',
        actionLabel: 'Continue',
        mascotAsset: NouraMascotAssets.curious,
        mascotLabel: 'NOURA considers your body details',
        mascotPlacement: NouraMascotPlacement.bottomCrop,
        // Mascot: x (-1 left, 0 center, 1 right), y (-1 top, 1 bottom).
        mascotAlignment: const Alignment(-1, 1),
        mascotHeight: 184,
        compactMascotHeight: 112,
        mascotMaxWidth: 260,
        cardOverlap: 10,
        backgroundAsset: NouraBackgroundAssets.bodyDetails,
        onAction: _submit,
        children: [
          Text('Equation input', style: Theme.of(context).textTheme.labelLarge),
          const SizedBox(height: AppSpacing.xs),
          for (final sex in EquationSex.values) ...[
            OnboardingSelectionCard(
              key: Key('sex-${sex.name}'),
              title: sex.label,
              description:
                  'Uses the ${sex == EquationSex.female ? 'female' : 'male'} Mifflin–St Jeor constant.',
              selected: _equationSex == sex,
              onTap: () => setState(() {
                _equationSex = sex;
                _showSexError = false;
              }),
              icon: sex == EquationSex.female
                  ? Icons.female_rounded
                  : Icons.male_rounded,
              iconColor: sex == EquationSex.female
                  ? const Color(0xFFE78AAC)
                  : const Color(0xFF65A9D9),
              iconBackgroundColor: sex == EquationSex.female
                  ? const Color(0xFFFCE5EE)
                  : const Color(0xFFE1F2FC),
            ),
            if (sex != EquationSex.values.last)
              const SizedBox(height: AppSpacing.xs),
          ],
          if (_showSexError && _equationSex == null) ...[
            const SizedBox(height: AppSpacing.xs),
            const NouraInlineMessage(
              message: 'Select the equation that applies to this calculation.',
              key: Key('sex-error-hint'),
              tone: NouraMessageTone.error,
            ),
          ],
          const SizedBox(height: AppSpacing.md),
          _NumberField(
            key: const Key('age-field'),
            controller: _ageController,
            label: 'Age',
            suffix: 'years',
            decimal: false,
            validator: (value) => _validateInt(value, min: 18, max: 100),
          ),
          const SizedBox(height: AppSpacing.sm),
          _NumberField(
            key: const Key('height-field'),
            controller: _heightController,
            label: 'Height',
            suffix: 'cm',
            validator: (value) => _validateDouble(value, min: 100, max: 250),
          ),
          const SizedBox(height: AppSpacing.sm),
          _NumberField(
            key: const Key('current-weight-field'),
            controller: _currentWeightController,
            label: 'Current weight',
            suffix: 'kg',
            validator: (value) => _validateDouble(value, min: 30, max: 350),
          ),
          const SizedBox(height: AppSpacing.sm),
          _NumberField(
            key: const Key('target-weight-field'),
            controller: _targetWeightController,
            label: targetIsRequired
                ? 'Target weight'
                : 'Target weight (optional)',
            suffix: 'kg',
            validator: (value) => _validateTargetWeight(value, goal),
          ),
          const SizedBox(height: AppSpacing.xs),
          Text(
            'Used for progress tracking. It does not directly change your calorie estimate.',
            key: const Key('target-weight-helper'),
            style: Theme.of(context).textTheme.labelSmall,
          ),
          if (isBodyComposition) ...[
            const SizedBox(height: AppSpacing.xs),
            Text(
              'Scale weight does not fully reflect changes in fat mass and muscle mass.',
              key: const Key('body-composition-weight-note'),
              style: Theme.of(context).textTheme.labelSmall,
            ),
          ],
          const SizedBox(height: AppSpacing.md),
          Text(
            'For adults 18+ only. Not intended for pregnancy or breastfeeding. '
            'This is an estimate, not medical advice.',
            key: const Key('calculation-disclaimer'),
            style: Theme.of(context).textTheme.labelSmall,
          ),
        ],
      ),
    );
  }

  String? _validateInt(String? input, {required int min, required int max}) {
    final value = int.tryParse(input?.trim() ?? '');
    if (value == null || value < min || value > max) {
      return 'Enter a whole number from $min to $max.';
    }
    return null;
  }

  String? _validateDouble(
    String? input, {
    required double min,
    required double max,
  }) {
    final value = double.tryParse(input?.trim() ?? '');
    if (value == null || !value.isFinite || value < min || value > max) {
      return 'Enter a number from ${min.toInt()} to ${max.toInt()}.';
    }
    return null;
  }

  String? _validateTargetWeight(String? input, NutritionGoalSelection goal) {
    final trimmed = input?.trim() ?? '';
    final target = trimmed.isEmpty ? null : double.tryParse(trimmed);
    final current = double.tryParse(_currentWeightController.text.trim());
    if (trimmed.isNotEmpty && target == null) {
      return 'Enter a number from 30 to 350.';
    }
    if (target != null && !target.isFinite) {
      return 'Enter a number from 30 to 350.';
    }
    if (current == null || !current.isFinite) {
      if (target == null &&
          (goal.weightGoal == WeightGoal.loseWeight ||
              goal.weightGoal == WeightGoal.gainWeight)) {
        return 'Target weight is required for this goal.';
      }
      return null;
    }
    return OnboardingValidators.targetWeightError(
      goal: goal,
      currentWeightKg: current,
      targetWeightKg: target,
    );
  }

  void _submit() {
    final formIsValid = _formKey.currentState?.validate() ?? false;
    if (!formIsValid || _equationSex == null) {
      setState(() => _showSexError = _equationSex == null);
      return;
    }
    final targetText = _targetWeightController.text.trim();
    ref
        .read(onboardingControllerProvider.notifier)
        .saveBodyDetails(
          equationSex: _equationSex!,
          age: int.parse(_ageController.text.trim()),
          heightCm: double.parse(_heightController.text.trim()),
          currentWeightKg: double.parse(_currentWeightController.text.trim()),
          targetWeightKg: targetText.isEmpty ? null : double.parse(targetText),
        );
    context.pushNamed(AppRoutes.activityName);
  }
}

class _NumberField extends StatelessWidget {
  const _NumberField({
    required this.controller,
    required this.label,
    required this.suffix,
    required this.validator,
    this.decimal = true,
    super.key,
  });

  final TextEditingController controller;
  final String label;
  final String suffix;
  final FormFieldValidator<String> validator;
  final bool decimal;

  @override
  Widget build(BuildContext context) {
    return TextFormField(
      controller: controller,
      decoration: InputDecoration(
        labelText: label,
        suffixText: suffix,
        prefixIcon: Icon(switch (label) {
          'Age' => Icons.cake_outlined,
          'Height' => Icons.height_rounded,
          _ => Icons.monitor_weight_outlined,
        }),
      ),
      keyboardType: TextInputType.numberWithOptions(decimal: decimal),
      inputFormatters: [
        FilteringTextInputFormatter.allow(
          decimal ? RegExp(r'[0-9.]') : RegExp(r'[0-9]'),
        ),
      ],
      textInputAction: TextInputAction.next,
      autovalidateMode: AutovalidateMode.onUserInteraction,
      validator: validator,
    );
  }
}
