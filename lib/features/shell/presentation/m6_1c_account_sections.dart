import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_tokens.dart';

class M61cProfileHeroCard extends StatelessWidget {
  const M61cProfileHeroCard({
    required this.displayName,
    required this.isRestricted,
    required this.isSubmitting,
    required this.onEditPressed,
    super.key,
  });

  final String displayName;
  final bool isRestricted;
  final bool isSubmitting;
  final VoidCallback? onEditPressed;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final trimmedName = displayName.trim();
    final hasName = trimmedName.isNotEmpty;
    final textScale = MediaQuery.textScalerOf(context).scale(16) / 16;

    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [AppColors.of(context).hero, AppColors.of(context).hero],
        ),
        borderRadius: BorderRadius.circular(AppRadii.sheet),
        border: Border.all(color: Colors.white.withValues(alpha: 0.10)),
        boxShadow: AppShadows.surface,
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final useStackedLayout =
              constraints.maxWidth < 310 || textScale >= 1.35;
          final avatarRadius = useStackedLayout ? 24.0 : 28.0;

          final avatar = DecoratedBox(
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              border: Border.all(
                color: AppColors.of(context).lime.withValues(alpha: 0.28),
                width: 3,
              ),
            ),
            child: Padding(
              padding: const EdgeInsets.all(2),
              child: CircleAvatar(
                radius: avatarRadius,
                backgroundColor: AppColors.of(context).lime,
                child: !hasName
                    ? Icon(
                        Icons.person_rounded,
                        color: AppColors.of(context).onAccent,
                      )
                    : ExcludeSemantics(
                        child: Text(
                          trimmedName.characters.first.toUpperCase(),
                          style: theme.textTheme.headlineSmall?.copyWith(
                            color: AppColors.of(context).onAccent,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
              ),
            ),
          );

          final editButton = isRestricted
              ? null
              : _ProfileEditButton(
                  onPressed: isSubmitting ? null : onEditPressed,
                );

          final labelRow = Wrap(
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: AppSpacing.xs,
            runSpacing: AppSpacing.xxs,
            children: [
              Text(
                'Tên hiển thị',
                style: theme.textTheme.labelMedium?.copyWith(
                  color: AppColors.of(context).onHero,
                  fontWeight: FontWeight.w600,
                ),
              ),
              if (isSubmitting)
                DecoratedBox(
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(AppRadii.pill),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: AppSpacing.xs,
                      vertical: 2,
                    ),
                    child: Text(
                      'Đang cập nhật...',
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: AppColors.of(context).lime,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ),
            ],
          );

          final nameText = Text(
            hasName ? trimmedName : 'Chưa đặt tên',
            softWrap: true,
            style: theme.textTheme.titleLarge?.copyWith(
              color: Colors.white,
              fontWeight: FontWeight.w800,
              letterSpacing: -0.2,
              height: 1.24,
            ),
          );

          return Padding(
            padding: const EdgeInsets.all(AppSpacing.ml),
            child: useStackedLayout
                ? Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          avatar,
                          const SizedBox(width: AppSpacing.sm),
                          Expanded(child: labelRow),
                          if (editButton != null) ...[
                            const SizedBox(width: AppSpacing.xs),
                            editButton,
                          ],
                        ],
                      ),
                      const SizedBox(height: AppSpacing.sm),
                      nameText,
                    ],
                  )
                : Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      avatar,
                      const SizedBox(width: AppSpacing.md),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            labelRow,
                            const SizedBox(height: AppSpacing.xxs),
                            nameText,
                          ],
                        ),
                      ),
                      if (editButton != null) ...[
                        const SizedBox(width: AppSpacing.sm),
                        editButton,
                      ],
                    ],
                  ),
          );
        },
      ),
    );
  }
}

class _ProfileEditButton extends StatelessWidget {
  const _ProfileEditButton({required this.onPressed});

  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final enabled = onPressed != null;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: enabled ? 0.12 : 0.06),
        borderRadius: BorderRadius.circular(AppRadii.control),
        border: Border.all(
          color: Colors.white.withValues(alpha: enabled ? 0.18 : 0.08),
        ),
      ),
      child: IconButton(
        key: const Key('profile-edit'),
        tooltip: 'Sửa tên hiển thị',
        constraints: const BoxConstraints(
          minWidth: AppSizes.touchTarget,
          minHeight: AppSizes.touchTarget,
        ),
        color: enabled
            ? AppColors.of(context).lime
            : AppColors.of(context).onHero.withValues(alpha: 0.45),
        icon: const Icon(Icons.edit_outlined),
        onPressed: onPressed == null
            ? null
            : () {
                HapticFeedback.selectionClick();
                onPressed!();
              },
      ),
    );
  }
}

class M61cProfileRowData {
  const M61cProfileRowData({
    required this.icon,
    required this.title,
    required this.onTap,
    this.subtitle,
  });

  final IconData icon;
  final String title;
  final String? subtitle;
  final VoidCallback onTap;
}

class M61cProfileSectionCard extends StatelessWidget {
  const M61cProfileSectionCard({
    required this.title,
    required this.rows,
    super.key,
  });

  final String title;
  final List<M61cProfileRowData> rows;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.only(
            left: AppSpacing.xxs,
            bottom: AppSpacing.xs,
          ),
          child: Text(
            title,
            style: theme.textTheme.titleMedium?.copyWith(
              color: AppColors.of(context).textPrimary,
              fontWeight: FontWeight.w700,
              letterSpacing: -0.1,
            ),
          ),
        ),
        DecoratedBox(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(AppRadii.card),
            boxShadow: AppShadows.surface,
          ),
          child: Material(
            color: AppColors.of(context).surfacePrimary,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(AppRadii.card),
              side: BorderSide(color: AppColors.of(context).divider),
            ),
            clipBehavior: Clip.antiAlias,
            child: Column(
              children: [
                for (var i = 0; i < rows.length; i++) ...[
                  if (i > 0)
                    Divider(
                      height: 1,
                      thickness: 1,
                      indent: 68,
                      endIndent: AppSpacing.md,
                      color: AppColors.of(context).divider,
                    ),
                  _ProfileActionTile(data: rows[i]),
                ],
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _ProfileActionTile extends StatelessWidget {
  const _ProfileActionTile({required this.data});

  final M61cProfileRowData data;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return InkWell(
      onTap: () {
        HapticFeedback.selectionClick();
        data.onTap();
      },
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 60),
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.md,
            vertical: AppSpacing.sm,
          ),
          child: Row(
            children: [
              DecoratedBox(
                decoration: BoxDecoration(
                  color: AppColors.of(context).paleMint,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: SizedBox.square(
                  dimension: 40,
                  child: Icon(
                    data.icon,
                    size: AppSizes.iconMedium,
                    color: AppColors.of(context).secondary,
                  ),
                ),
              ),
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      data.title,
                      style: theme.textTheme.bodyLarge?.copyWith(
                        color: AppColors.of(context).textPrimary,
                        fontWeight: FontWeight.w600,
                        height: 1.25,
                      ),
                    ),
                    if (data.subtitle case final subtitle?) ...[
                      const SizedBox(height: 2),
                      Text(
                        subtitle,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: AppColors.of(context).textSecondary,
                          height: 1.35,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: AppSpacing.xs),
              Icon(
                Icons.chevron_right_rounded,
                size: AppSizes.iconStandard,
                color: AppColors.of(context).textSecondary,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
