import '../../../core/widgets/progress_value_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/router/app_routes.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../core/widgets/noura_inline_message.dart';
import '../../auth/application/auth_controller.dart';
import '../application/onboarding_controller.dart';
import '../domain/onboarding_profile.dart';
import '../domain/onboarding_validators.dart';
import 'widgets/onboarding_guide.dart';
import 'widgets/onboarding_step_scaffold.dart';
import '../../../core/widgets/noura_wrap_text.dart';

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
    return value.toString().replaceAll('.', ',');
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
    final goal = profile.goalSelection;
    // The outgoing route can still build while its owner's draft is cleared.
    if (goal == null) return const SizedBox.shrink();
    final targetIsRequired = profile.targetWeightIsRequired;
    final isBodyComposition =
        profile.nutritionFocus == NutritionFocus.muscleAndBodyComposition;
    return Form(
      key: _formKey,
      child: OnboardingStepScaffold(
        step: 2,
        stepLabel: 'Cơ thể',
        title: 'Chỉ số cơ thể của bạn',
        subtitle: 'NOURA ước tính nhu cầu năng lượng ngay trên máy bạn.',
        actionLabel: 'Tiếp tục',
        onAction: _submit,
        children: [
          NouraWrapText(
            'Bạn muốn dùng cách tính nào?',
            style: Theme.of(context).textTheme.labelLarge,
          ),
          const SizedBox(height: AppSpacing.xs),
          for (final sex in EquationSex.values) ...[
            OnboardingSelectionCard(
              key: Key('sex-${sex.name}'),
              title: sex == EquationSex.female ? 'Cho nữ' : 'Cho nam',
              selected: _equationSex == sex,
              onTap: () => setState(() {
                _equationSex = sex;
                _showSexError = false;
              }),
              icon: sex == EquationSex.female
                  ? Icons.female_rounded
                  : Icons.male_rounded,
            ),
            if (sex != EquationSex.values.last)
              const SizedBox(height: AppSpacing.xs),
          ],
          const OnboardingGuide(
            key: Key('body-guide'),
            title: 'Vì sao cần thông tin này?',
            children: [
              NouraWrapText(
                'NOURA dùng công thức Mifflin–St Jeor để ước tính năng lượng khi nghỉ ngơi. Công thức này dùng tuổi, chiều cao, cân nặng hiện tại và có hai cách tính cho nữ và nam.',
              ),
            ],
          ),
          if (_showSexError && _equationSex == null) ...[
            const SizedBox(height: AppSpacing.xs),
            const NouraInlineMessage(
              message: 'Hãy chọn cách tính cho nữ hoặc cho nam.',
              key: Key('sex-error-hint'),
              tone: NouraMessageTone.error,
            ),
          ],
          const SizedBox(height: AppSpacing.md),
          _NumberField(
            key: const Key('age-field'),
            controller: _ageController,
            icon: Icons.cake_outlined,
            label: 'Tuổi',
            suffix: 'tuổi',
            decimal: false,
            validator: (value) => _validateInt(value, min: 18, max: 100),
          ),
          const SizedBox(height: AppSpacing.sm),
          _NumberField(
            key: const Key('height-field'),
            controller: _heightController,
            icon: Icons.height_rounded,
            label: 'Chiều cao',
            suffix: 'cm',
            validator: (value) => _validateDouble(value, min: 100, max: 250),
          ),
          const SizedBox(height: AppSpacing.sm),
          _NumberField(
            key: const Key('current-weight-field'),
            controller: _currentWeightController,
            icon: Icons.monitor_weight_outlined,
            label: 'Cân nặng hiện tại',
            suffix: 'kg',
            validator: (value) => _validateDouble(value, min: 30, max: 350),
          ),
          const SizedBox(height: AppSpacing.sm),
          _NumberField(
            key: const Key('target-weight-field'),
            controller: _targetWeightController,
            icon: Icons.monitor_weight_outlined,
            label: targetIsRequired
                ? 'Cân nặng mục tiêu'
                : 'Cân nặng mục tiêu (tùy chọn)',
            suffix: 'kg',
            validator: (value) => _validateTargetWeight(value, goal),
          ),
          const SizedBox(height: AppSpacing.xs),
          NouraWrapText(
            'Cân nặng mục tiêu chỉ dùng để theo dõi tiến trình.',
            key: const Key('target-weight-helper'),
            style: Theme.of(context).textTheme.labelSmall,
          ),
          if (isBodyComposition) ...[
            const SizedBox(height: AppSpacing.xs),
            NouraWrapText(
              'Cân nặng không phản ánh đầy đủ thay đổi về lượng mỡ và khối lượng cơ.',
              key: const Key('body-composition-weight-note'),
              style: Theme.of(context).textTheme.labelSmall,
            ),
          ],
          const SizedBox(height: AppSpacing.md),
          NouraWrapText(
            'Chỉ dành cho người từ 18 tuổi, không áp dụng khi mang thai hoặc cho con bú. '
            'Kết quả ước tính không thay thế tư vấn y tế.',
            key: const Key('calculation-disclaimer'),
            style: Theme.of(context).textTheme.labelSmall,
          ),
        ],
      ),
    );
  }

  String? _validateInt(String? input, {required int min, required int max}) {
    final text = input?.trim() ?? '';
    final value = RegExp(r'^[0-9]+$').hasMatch(text)
        ? int.tryParse(text, radix: 10)
        : null;
    if (value == null || value < min || value > max) {
      return 'Nhập số nguyên từ $min đến $max.';
    }
    return null;
  }

  // Validate the entire input. Removing punctuation while typing can silently
  // turn 30,5 kg into another valid weight (305 kg).
  static double? _parseMeasurement(String? input) {
    final text = input?.trim() ?? '';
    if (!RegExp(r'^[0-9]+(?:[.,][0-9]{1,2})?$').hasMatch(text)) return null;
    final value = double.tryParse(text.replaceAll(',', '.'));
    return value != null && value.isFinite ? value : null;
  }

  String? _validateDouble(
    String? input, {
    required double min,
    required double max,
  }) {
    final value = _parseMeasurement(input);
    if (value == null && input != null && input.trim().isNotEmpty) {
      return 'Nhập số có tối đa 2 chữ số thập phân.';
    }
    if (value == null || value < min || value > max) {
      return 'Nhập số từ ${min.toInt()} đến ${max.toInt()}.';
    }
    return null;
  }

  String? _validateTargetWeight(String? input, NutritionGoalSelection goal) {
    final trimmed = input?.trim() ?? '';
    final target = _parseMeasurement(trimmed);
    final current = _parseMeasurement(_currentWeightController.text);
    if (trimmed.isNotEmpty && target == null) {
      return 'Nhập số có tối đa 2 chữ số thập phân.';
    }
    if (current == null) {
      if (target == null &&
          (goal.weightGoal == WeightGoal.loseWeight ||
              goal.weightGoal == WeightGoal.gainWeight)) {
        return 'Hãy nhập cân nặng mục tiêu.';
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
    ref
        .read(onboardingControllerProvider.notifier)
        .saveBodyDetails(
          equationSex: _equationSex!,
          age: int.parse(_ageController.text.trim(), radix: 10),
          heightCm: _parseMeasurement(_heightController.text)!,
          currentWeightKg: _parseMeasurement(_currentWeightController.text)!,
          targetWeightKg: _parseMeasurement(_targetWeightController.text),
        );
    context.pushNamed(AppRoutes.activityName);
  }
}

class _NumberField extends StatelessWidget {
  const _NumberField({
    required this.controller,
    required this.icon,
    required this.label,
    required this.suffix,
    required this.validator,
    this.decimal = true,
    super.key,
  });

  final TextEditingController controller;
  final IconData icon;
  final String label;
  final String suffix;
  final FormFieldValidator<String> validator;
  final bool decimal;

  @override
  Widget build(BuildContext context) {
    // Keep long labels out of the input on narrow screens so the unit never clips.
    final compact =
        MediaQuery.sizeOf(context).width < 412 ||
        MediaQuery.textScalerOf(context).scale(16) > 19;
    final field = TextFormField(
      controller: controller,
      keyboardType: TextInputType.none,
      showCursor: false,
      onTap: () async {
        final age = !decimal, height = suffix == 'cm';
        final container = ProviderScope.containerOf(context, listen: false);
        final draft = container.read(onboardingDraftIdentityProvider);
        final result = await pickBodyValue(
          context,
          label: label,
          unit: suffix,
          value: controller.text,
          seedHundredths: age
              ? 2500
              : height
              ? 17000
              : 6500,
          minHundredths: age
              ? 1800
              : height
              ? 10000
              : 3000,
          maxHundredths: age
              ? 10000
              : height
              ? 25000
              : 35000,
          integer: age,
          // The picker is on a separate Navigator route. Do not keep the old
          // owner's value visible while the underlying form is replaced.
          sheetBuilder: (_, sheet) => Consumer(
            builder: (context, ref, _) {
              if (identical(
                ref.watch(onboardingDraftIdentityProvider),
                draft,
              )) {
                return sheet!;
              }
              final route = ModalRoute.of(context);
              WidgetsBinding.instance.addPostFrameCallback((_) {
                if (route != null && route.isActive) {
                  route.navigator?.removeRoute(route);
                }
              });
              return const SizedBox.shrink();
            },
          ),
        );
        if (context.mounted &&
            result != null &&
            identical(container.read(onboardingDraftIdentityProvider), draft)) {
          controller.text = result;
        }
      },
      decoration: InputDecoration(
        suffixIcon: const Icon(Icons.unfold_more_rounded),
        labelText: compact ? null : label,
        floatingLabelBehavior: FloatingLabelBehavior.always,
        suffixText: suffix,
        prefixIcon: compact ? null : Icon(icon),
        errorMaxLines: 3,
      ),

      textInputAction: TextInputAction.next,
      autovalidateMode: AutovalidateMode.onUserInteraction,
      validator: validator,
    );
    if (!compact) return field;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Icon(icon, size: 18, color: Theme.of(context).colorScheme.primary),
            const SizedBox(width: AppSpacing.xs),
            Expanded(
              child: ExcludeSemantics(
                child: NouraWrapText(
                  label,
                  style: Theme.of(context).textTheme.labelLarge,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.xxs),
        Semantics(label: label, child: field),
      ],
    );
  }
}
