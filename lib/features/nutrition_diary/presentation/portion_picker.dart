import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../core/vi_format.dart';
import '../../../core/widgets/noura_buttons.dart';
import '../application/portion_reference.dart';
import 'm6_1d_food_controls.dart';
import 'm6_1f_food_detail.dart';

class PortionPicker extends StatefulWidget {
  const PortionPicker({
    required this.choices,
    required this.selected,
    required this.onSelect,
    super.key,
  });

  final List<PortionReference> choices;
  final PortionEstimate? selected;
  final ValueChanged<PortionEstimate> onSelect;

  @override
  State<PortionPicker> createState() => _PortionPickerState();
}

class _PortionPickerState extends State<PortionPicker> {
  bool _showBasis = false;

  @override
  Widget build(BuildContext context) {
    final value = widget.selected;
    final theme = Theme.of(context);
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    final basisText = value != null
        ? '${value.ref.basis}. Bạn có thể sửa số gam bên dưới.'
        : widget.choices.first.basis;

    VoidCallback? pick(PortionReference ref) {
      final portion = PortionEstimate.from(ref, value?.hundredths ?? 100);
      return portion == null ? null : () => widget.onSelect(portion);
    }

    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.xs + 2),
      child: Material(
        color: AppColors.of(context).surfaceElevated,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadii.card),
          side: BorderSide(color: AppColors.of(context).divider),
        ),
        clipBehavior: Clip.antiAlias,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(
            AppSpacing.xs + 2,
            AppSpacing.xs,
            AppSpacing.xxs + 2,
            AppSpacing.xs + 2,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Expanded(
                    child: Wrap(
                      spacing: AppSpacing.xs - 2,
                      runSpacing: AppSpacing.xs - 2,
                      children: [
                        for (final choice in widget.choices)
                          _PortionUnitPill(
                            key: Key('portion-${choice.name}'),
                            choice: choice,
                            selected: value?.ref == choice,
                            reduceMotion: reduceMotion,
                            onTap: pick(choice),
                          ),
                      ],
                    ),
                  ),
                  IconButton(
                    key: const Key('portion-basis-info'),
                    tooltip: 'Cơ sở ước tính khẩu phần',
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints(
                      minWidth: AppSizes.touchTarget,
                      minHeight: AppSizes.touchTarget,
                    ),
                    color: _showBasis
                        ? AppColors.of(context).secondary
                        : AppColors.of(context).textSecondary,
                    icon: Icon(
                      _showBasis
                          ? Icons.info_rounded
                          : Icons.info_outline_rounded,
                      size: 19,
                    ),
                    onPressed: () {
                      HapticFeedback.selectionClick();
                      setState(() => _showBasis = !_showBasis);
                    },
                  ),
                ],
              ),
              if (value != null) ...[
                const SizedBox(height: AppSpacing.xs),
                Padding(
                  padding: const EdgeInsets.only(right: AppSpacing.xxs),
                  child: _PortionStepperBar(
                    estimate: value,
                    reduceMotion: reduceMotion,
                    onSelect: widget.onSelect,
                  ),
                ),
              ],
              if (reduceMotion) ...[
                if (_showBasis)
                  Padding(
                    padding: const EdgeInsets.only(
                      top: AppSpacing.xs,
                      right: AppSpacing.xs,
                    ),
                    child: Text(
                      basisText,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: AppColors.of(context).textSecondary,
                        height: 1.4,
                      ),
                    ),
                  ),
              ] else
                AnimatedSwitcher(
                  duration: AppDurations.micro,
                  switchInCurve: AppMotion.standardCurve,
                  switchOutCurve: AppMotion.standardCurve,
                  child: _showBasis
                      ? Padding(
                          key: const ValueKey('basis-open'),
                          padding: const EdgeInsets.only(
                            top: AppSpacing.xs,
                            right: AppSpacing.xs,
                          ),
                          child: Text(
                            basisText,
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: AppColors.of(context).textSecondary,
                              height: 1.4,
                            ),
                          ),
                        )
                      : const SizedBox.shrink(key: ValueKey('basis-closed')),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _PortionUnitPill extends StatelessWidget {
  const _PortionUnitPill({
    required this.choice,
    required this.selected,
    required this.reduceMotion,
    required this.onTap,
    super.key,
  });

  final PortionReference choice;
  final bool selected;
  final bool reduceMotion;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final enabled = onTap != null;
    final unitText = choice.unit;
    final gramsText = '≈ ${viNumber(choice.perUnit)} g';

    return Semantics(
      button: true,
      selected: selected,
      enabled: enabled,
      label: '1 $unitText $gramsText',
      child: AnimatedContainer(
        duration: reduceMotion ? Duration.zero : AppDurations.micro,
        curve: AppMotion.standardCurve,
        decoration: BoxDecoration(
          color: selected
              ? AppColors.of(context).primary
              : AppColors.of(context).surfacePrimary,
          borderRadius: BorderRadius.circular(AppRadii.control - 2),
          border: Border.all(
            color: selected
                ? AppColors.of(context).primary
                : AppColors.of(context).divider,
            width: selected ? 1.5 : 1,
          ),
        ),
        child: Material(
          type: MaterialType.transparency,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppRadii.control - 2),
          ),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onTap == null
                ? null
                : () {
                    HapticFeedback.selectionClick();
                    onTap!();
                  },
            child: ConstrainedBox(
              constraints: const BoxConstraints(
                minHeight: AppSizes.touchTarget,
              ),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: AppSpacing.xs + 1,
                  vertical: AppSpacing.xxs,
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (selected) ...[
                      Icon(
                        Icons.check_rounded,
                        size: 16,
                        color: AppColors.of(context).onPrimary,
                      ),
                      const SizedBox(width: 4),
                    ],
                    Flexible(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            unitText,
                            style: theme.textTheme.labelMedium?.copyWith(
                              color: selected
                                  ? AppColors.of(context).onPrimary
                                  : AppColors.of(context).textPrimary,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          Text(
                            gramsText,
                            style: theme.textTheme.labelSmall?.copyWith(
                              color: selected
                                  ? AppColors.of(context).onPrimary
                                  : AppColors.of(context).textSecondary,
                              fontWeight: FontWeight.w600,
                              fontFeatures: const [
                                FontFeature.tabularFigures(),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _PortionStepperBar extends StatelessWidget {
  const _PortionStepperBar({
    required this.estimate,
    required this.reduceMotion,
    required this.onSelect,
  });

  final PortionEstimate estimate;
  final bool reduceMotion;
  final ValueChanged<PortionEstimate> onSelect;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final minus = PortionEstimate.from(estimate.ref, estimate.hundredths - 50);
    final plus = PortionEstimate.from(estimate.ref, estimate.hundredths + 50);

    Widget stepButton(int step, PortionEstimate? target) =>
        IconButton.filledTonal(
          key: Key('portion-step-$step'),
          constraints: const BoxConstraints(
            minWidth: AppSizes.touchTarget,
            minHeight: AppSizes.touchTarget,
          ),
          style: IconButton.styleFrom(
            backgroundColor: target == null
                ? AppColors.of(context).surfaceInteractive
                : AppColors.of(context).surfaceSelected,
            foregroundColor: target == null
                ? AppColors.of(context).textDisabled
                : AppColors.of(context).primary,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(AppRadii.control - 2),
            ),
          ),
          tooltip: step < 0
              ? 'Bớt nửa ${estimate.ref.unit}'
              : 'Thêm nửa ${estimate.ref.unit}',
          onPressed: target == null
              ? null
              : () {
                  HapticFeedback.selectionClick();
                  onSelect(target);
                },
          icon: Icon(step < 0 ? Icons.remove_rounded : Icons.add_rounded),
        );

    return DecoratedBox(
      decoration: BoxDecoration(
        color: AppColors.of(context).surfacePrimary,
        borderRadius: BorderRadius.circular(AppRadii.control - 2),
        border: Border.all(color: AppColors.of(context).divider),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.xs,
          vertical: AppSpacing.xxs + 2,
        ),
        child: Row(
          children: [
            stepButton(-50, minus),
            const SizedBox(width: AppSpacing.xs),
            Expanded(
              child: Semantics(
                liveRegion: true,
                child: AnimatedSwitcher(
                  duration: reduceMotion ? Duration.zero : AppDurations.micro,
                  switchInCurve: AppMotion.standardCurve,
                  child: Column(
                    key: ValueKey(
                      '${estimate.ref.name}-${estimate.hundredths}',
                    ),
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        '${viNumber(estimate.count)} ${estimate.ref.unit}',
                        textAlign: TextAlign.center,
                        style: theme.textTheme.titleSmall?.copyWith(
                          color: AppColors.of(context).textPrimary,
                          fontWeight: FontWeight.w700,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                      if (estimate.hundredths != 100)
                        Text(
                          '≈ ${viNumber(estimate.grams)} g',
                          textAlign: TextAlign.center,
                          style: theme.textTheme.labelMedium?.copyWith(
                            color: AppColors.of(context).secondary,
                            fontWeight: FontWeight.w700,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),
            const SizedBox(width: AppSpacing.xs),
            stepButton(50, plus),
          ],
        ),
      ),
    );
  }
}

class PhoSampleCard extends StatefulWidget {
  const PhoSampleCard(this.initial, {super.key, this.onCreate});
  final ValueChanged<PhoServing>? onCreate;
  final PhoServing initial;

  @override
  State<PhoSampleCard> createState() => _PhoSampleCardState();
}

class _PhoSampleCardState extends State<PhoSampleCard> {
  late PhoServing choice = widget.initial;

  @override
  void didUpdateWidget(PhoSampleCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.initial != widget.initial) choice = widget.initial;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final sample = choice.kind;
    final scale = choice.quarters;
    String amount(int number) => viInteger((number * scale + 2) ~/ 4);
    double macroValue(int tenths) => ((tenths * scale + 2) ~/ 4) / 10;
    String nutrient(int tenths) =>
        viNumber(macroValue(tenths).toStringAsFixed(1));

    Widget macroLine(String label, String value, Color color) => Row(
      children: [
        DecoratedBox(
          decoration: BoxDecoration(
            color: color,
            borderRadius: BorderRadius.circular(4),
          ),
          child: const SizedBox.square(dimension: 9),
        ),
        const SizedBox(width: AppSpacing.xs),
        Expanded(
          child: Text(
            label,
            style: theme.textTheme.bodySmall?.copyWith(
              color: AppColors.of(context).textSecondary,
            ),
          ),
        ),
        Text(
          '$value g',
          style: theme.textTheme.bodySmall?.copyWith(
            color: AppColors.of(context).textPrimary,
            fontWeight: FontWeight.w700,
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
      ],
    );

    return Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.xxs,
        vertical: AppSpacing.xs,
      ),
      child: Material(
        color: AppColors.of(context).surfacePrimary,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadii.card),
          side: BorderSide(color: AppColors.of(context).divider),
        ),
        clipBehavior: Clip.antiAlias,
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.md),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  DecoratedBox(
                    decoration: BoxDecoration(
                      color: AppColors.of(context).paleMint,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: SizedBox.square(
                      dimension: 40,
                      child: Icon(
                        Icons.ramen_dining_outlined,
                        size: 22,
                        color: AppColors.of(context).secondary,
                      ),
                    ),
                  ),
                  const SizedBox(width: AppSpacing.sm),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Phở · Ước tính một tô',
                          style: theme.textTheme.titleMedium?.copyWith(
                            color: AppColors.of(context).textPrimary,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: AppSpacing.xxs),
                        M61dEstimateBadge(
                          label: widget.onCreate == null
                              ? 'Chỉ tham khảo'
                              : 'Chưa lưu vào ngày',
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: AppSpacing.sm),
              Wrap(
                spacing: AppSpacing.xs,
                runSpacing: AppSpacing.xs,
                children: [
                  for (final option in PhoSample.values)
                    M61dSelectPill(
                      key: Key('pho-${option.name}'),
                      label: option.label,
                      selected: sample == option,
                      onTap: () => setState(
                        () => choice = (kind: option, quarters: scale),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: AppSpacing.xs),
              Wrap(
                spacing: AppSpacing.xs,
                runSpacing: AppSpacing.xs,
                children: [
                  for (final entry in const {
                    3: 'Nhỏ · ¾',
                    4: 'Vừa · 1',
                    5: 'Lớn · 1¼',
                  }.entries)
                    M61dSelectPill(
                      key: Key('pho-size-${entry.key}'),
                      label: entry.value,
                      selected: scale == entry.key,
                      onTap: () => setState(
                        () => choice = (kind: sample, quarters: entry.key),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: AppSpacing.sm + 2),
              DecoratedBox(
                decoration: BoxDecoration(
                  color: AppColors.of(context).surfaceElevated,
                  borderRadius: BorderRadius.circular(AppRadii.control),
                  border: Border.all(color: AppColors.of(context).divider),
                ),
                child: Padding(
                  padding: const EdgeInsets.all(AppSpacing.sm + 2),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      LayoutBuilder(
                        builder: (context, constraints) {
                          final ring = Semantics(
                            liveRegion: true,
                            child: M61fMacroRing(
                              kcalText: '≈ ${amount(sample.kcal)} kcal',
                              carb: macroValue(sample.carb10),
                              protein: macroValue(sample.protein10),
                              fat: macroValue(sample.fat10),
                              size: 92,
                            ),
                          );
                          final macros = Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              macroLine(
                                'Tinh bột',
                                nutrient(sample.carb10),
                                AppColors.of(context).metricCarbohydrate,
                              ),
                              const SizedBox(height: 6),
                              macroLine(
                                'Đạm',
                                nutrient(sample.protein10),
                                AppColors.of(context).metricProtein,
                              ),
                              const SizedBox(height: 6),
                              macroLine(
                                'Chất béo',
                                nutrient(sample.fat10),
                                AppColors.of(context).metricFat,
                              ),
                            ],
                          );
                          final scaleFactor =
                              MediaQuery.textScalerOf(context).scale(16) / 16;
                          if (constraints.maxWidth < 290 ||
                              scaleFactor >= 1.35) {
                            return Column(
                              children: [
                                Center(child: ring),
                                const SizedBox(height: AppSpacing.xs),
                                macros,
                              ],
                            );
                          }
                          return Row(
                            children: [
                              ring,
                              const SizedBox(width: AppSpacing.md),
                              Expanded(child: macros),
                            ],
                          );
                        },
                      ),
                      Divider(
                        height: AppSpacing.md,
                        color: AppColors.of(context).divider,
                      ),
                      Text(
                        '${amount(sample.noodles)} g bánh phở · ${amount(sample.meat)} g thịt · ${amount(sample.broth)} ml nước dùng',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: AppColors.of(context).textSecondary,
                          fontWeight: FontWeight.w500,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              if (widget.onCreate != null) ...[
                const SizedBox(height: AppSpacing.sm + 2),
                NouraPrimaryButton(
                  key: const Key('pho-create'),
                  onPressed: () => widget.onCreate!(choice),
                  leadingIcon: Icons.add_circle_outline,
                  label: 'Tạo món của tôi từ tô này',
                ),
              ],
              Theme(
                data: theme.copyWith(dividerColor: Colors.transparent),
                child: ExpansionTile(
                  title: Text(
                    'Cách ước tính',
                    style: theme.textTheme.labelLarge?.copyWith(
                      color: AppColors.of(context).secondary,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  iconColor: AppColors.of(context).secondary,
                  collapsedIconColor: AppColors.of(context).textSecondary,
                  tilePadding: EdgeInsets.zero,
                  childrenPadding: const EdgeInsets.only(bottom: AppSpacing.xs),
                  children: [
                    Text(
                      widget.onCreate == null
                          ? 'Chỉ tham khảo. Phở chưa có trong danh mục để lưu vào tổng ngày. Viện Dinh dưỡng · 500 món ăn thông dụng, tr. ${sample.page}. Suất mẫu gồm ${sample.noodles} g bánh, ${sample.meat} g thịt, ${sample.broth} ml nước dùng, ${sample.onion} g hành và 3 g mỡ.'
                          : 'Giá trị ước tính. Viện Dinh dưỡng · 500 món ăn thông dụng, tr. ${sample.page}. Suất mẫu gồm ${sample.noodles} g bánh, ${sample.meat} g thịt, ${sample.broth} ml nước dùng, ${sample.onion} g hành và 3 g mỡ. Phần nhỏ bằng ¾ và phần lớn bằng 1¼ suất mẫu.',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: AppColors.of(context).textSecondary,
                        height: 1.45,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
