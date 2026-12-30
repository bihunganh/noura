import 'package:flutter/material.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_tokens.dart';
import '../domain/nutrition_food.dart';

class FoodSourceDetails extends StatelessWidget {
  const FoodSourceDetails(this.source, {super.key});
  final NutritionFoodSource source;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final (label, summary, icon) = switch (source.type) {
      'usda_fdc' => (
        'USDA FoodData Central',
        'Cơ sở dữ liệu USDA',
        Icons.verified_outlined,
      ),
      'manufacturer_label' => (
        'Nhãn của nhà sản xuất',
        'Nhãn trên bao bì',
        Icons.inventory_2_outlined,
      ),
      _ => ('Công thức NOURA', 'Công thức của NOURA', Icons.menu_book_outlined),
    };
    final reference = source.reference.replaceFirst(RegExp('^fdc:'), '');

    return Padding(
      padding: const EdgeInsets.only(top: AppSpacing.xs),
      child: Material(
        color: AppColors.of(context).surfaceElevated,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadii.control),
          side: BorderSide(color: AppColors.of(context).divider),
        ),
        clipBehavior: Clip.antiAlias,
        child: Theme(
          data: theme.copyWith(dividerColor: Colors.transparent),
          child: ExpansionTile(
            key: const Key('nutrition-source-details'),
            leading: DecoratedBox(
              decoration: BoxDecoration(
                color: AppColors.of(context).paleMint,
                borderRadius: BorderRadius.circular(10),
              ),
              child: SizedBox.square(
                dimension: 36,
                child: Icon(
                  icon,
                  size: 18,
                  color: AppColors.of(context).secondary,
                ),
              ),
            ),
            title: Text(
              'Nguồn dinh dưỡng',
              style: theme.textTheme.titleSmall?.copyWith(
                color: AppColors.of(context).textPrimary,
                fontWeight: FontWeight.w700,
              ),
            ),
            subtitle: Text(
              summary,
              style: theme.textTheme.bodySmall?.copyWith(
                color: AppColors.of(context).textSecondary,
              ),
            ),
            iconColor: AppColors.of(context).secondary,
            collapsedIconColor: AppColors.of(context).textSecondary,
            tilePadding: const EdgeInsets.symmetric(
              horizontal: AppSpacing.sm + 2,
              vertical: AppSpacing.xxs,
            ),
            childrenPadding: const EdgeInsets.fromLTRB(
              AppSpacing.md,
              0,
              AppSpacing.md,
              AppSpacing.md,
            ),
            expandedCrossAxisAlignment: CrossAxisAlignment.stretch,
            expandedAlignment: Alignment.centerLeft,
            children: [
              Divider(height: 1, color: AppColors.of(context).divider),
              const SizedBox(height: AppSpacing.sm),
              _SourceInfoRow(
                label: 'Nguồn đối chiếu',
                value: '$label · Mã $reference',
              ),
              const SizedBox(height: AppSpacing.xs),
              _SourceInfoRow(label: 'Phiên bản', value: source.version),
              const SizedBox(height: AppSpacing.xs),
              if (source.preparation == 'cooked, unenriched, without salt') ...[
                const _SourceInfoRow(
                  label: 'Cách chế biến',
                  value: 'Đã nấu chín, không bổ sung vi chất, không thêm muối',
                ),
                const SizedBox(height: AppSpacing.xs),
              ],
              _SourceInfoRow(label: 'Mô tả gốc', value: source.preparation),
              if (source.attribution case final attribution?) ...[
                const SizedBox(height: AppSpacing.sm),
                DecoratedBox(
                  decoration: BoxDecoration(
                    color: AppColors.of(context).surfacePrimary,
                    borderRadius: BorderRadius.circular(AppRadii.small + 4),
                    border: Border.all(color: AppColors.of(context).divider),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.all(AppSpacing.xs + 2),
                    child: Text(
                      attribution,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: AppColors.of(context).textSecondary,
                        height: 1.4,
                      ),
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _SourceInfoRow extends StatelessWidget {
  const _SourceInfoRow({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: theme.textTheme.labelSmall?.copyWith(
            color: AppColors.of(context).textSecondary,
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(height: 2),
        Text(
          value,
          style: theme.textTheme.bodyMedium?.copyWith(
            color: AppColors.of(context).textPrimary,
            fontWeight: FontWeight.w500,
            height: 1.35,
          ),
        ),
      ],
    );
  }
}
