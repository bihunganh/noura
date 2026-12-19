import 'package:flutter/material.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../core/widgets/noura_wrap_text.dart';

class M61cIntroCue {
  const M61cIntroCue({required this.icon, required this.label});

  final IconData icon;
  final String label;
}

class M61cIntroCard extends StatelessWidget {
  const M61cIntroCard({
    required this.pageIndex,
    required this.currentIndex,
    required this.pageCount,
    required this.stepBadge,
    required this.title,
    required this.description,
    required this.cues,
    super.key,
  });

  final int pageIndex;
  final int currentIndex;
  final int pageCount;
  final String stepBadge;
  final String title;
  final String description;
  final List<M61cIntroCue> cues;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final textScale = MediaQuery.textScalerOf(context).scale(16) / 16;
    final compactPadding = textScale >= 1.4 || cues.isEmpty;

    return DecoratedBox(
      decoration: BoxDecoration(
        color: AppColors.of(context).surfacePrimary,
        borderRadius: BorderRadius.circular(AppRadii.card),
        border: Border.all(color: AppColors.of(context).divider),
        boxShadow: AppShadows.surface,
      ),
      child: Padding(
        padding: EdgeInsets.symmetric(
          horizontal: compactPadding ? AppSpacing.sm : AppSpacing.md,
          vertical: compactPadding ? AppSpacing.sm : AppSpacing.sm + 2,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (cues.isNotEmpty)
              Center(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: switch (pageIndex) {
                      0 => AppColors.of(context).yellow,
                      1 => AppColors.of(context).mint,
                      _ => AppColors.of(context).lilac,
                    },
                    borderRadius: BorderRadius.circular(AppRadii.pill),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: AppSpacing.sm,
                      vertical: AppSpacing.xxs,
                    ),
                    child: NouraWrapText(
                      stepBadge,
                      textAlign: TextAlign.center,
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: AppColors.of(context).onAccent,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 0.1,
                      ),
                    ),
                  ),
                ),
              ),
            const SizedBox(height: AppSpacing.xs),
            NouraWrapText(
              title,
              key: Key('intro-title-$pageIndex'),
              textAlign: TextAlign.center,
              style:
                  (compactPadding
                          ? theme.textTheme.titleLarge
                          : theme.textTheme.headlineSmall)
                      ?.copyWith(
                        color: AppColors.of(context).textPrimary,
                        fontWeight: FontWeight.w800,
                        letterSpacing: -0.3,
                        height: 1.15,
                      ),
            ),
            const SizedBox(height: AppSpacing.xxs + 2),
            NouraWrapText(
              description,
              textAlign: TextAlign.center,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: AppColors.of(context).textSecondary,
                height: 1.38,
              ),
            ),
            if (cues.isNotEmpty) ...[
              const SizedBox(height: AppSpacing.xs + 2),
              Wrap(
                alignment: WrapAlignment.center,
                spacing: AppSpacing.xxs + 2,
                runSpacing: AppSpacing.xxs + 2,
                children: [for (final cue in cues) _IntroCueChip(cue: cue)],
              ),
            ],
            const SizedBox(height: AppSpacing.sm),
            M61cIntroPageIndicator(
              currentIndex: currentIndex,
              pageCount: pageCount,
            ),
          ],
        ),
      ),
    );
  }
}

class _IntroCueChip extends StatelessWidget {
  const _IntroCueChip({required this.cue});

  final M61cIntroCue cue;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        color: AppColors.of(context).surfaceElevated,
        borderRadius: BorderRadius.circular(AppRadii.pill),
        border: Border.all(color: AppColors.of(context).divider),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.xs + 2,
          vertical: AppSpacing.xxs,
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(cue.icon, size: 14, color: AppColors.of(context).secondary),
            const SizedBox(width: AppSpacing.xxs),
            Flexible(
              child: NouraWrapText(
                cue.label,
                style: Theme.of(context).textTheme.labelSmall?.copyWith(
                  color: AppColors.of(context).textPrimary,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class M61cIntroPageIndicator extends StatelessWidget {
  const M61cIntroPageIndicator({
    required this.currentIndex,
    required this.pageCount,
    super.key,
  });

  final int currentIndex;
  final int pageCount;

  @override
  Widget build(BuildContext context) {
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    return Semantics(
      label: 'Trang ${currentIndex + 1} trên $pageCount',
      liveRegion: true,
      child: ExcludeSemantics(
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: List.generate(
            pageCount,
            (index) => AnimatedContainer(
              key: Key('intro-indicator-$index'),
              duration: reduceMotion ? Duration.zero : AppDurations.selection,
              curve: AppMotion.standardCurve,
              margin: const EdgeInsets.symmetric(horizontal: AppSpacing.xxs),
              width: index == currentIndex ? 28 : 8,
              height: 8,
              decoration: BoxDecoration(
                color: index == currentIndex
                    ? AppColors.of(context).primary
                    : AppColors.of(context).divider,
                borderRadius: BorderRadius.circular(AppRadii.pill),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
