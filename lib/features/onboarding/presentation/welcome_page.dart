import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../../app/router/app_routes.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../core/widgets/noura_buttons.dart';

class WelcomePage extends StatelessWidget {
  const WelcomePage({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, constraints) {
            return SingleChildScrollView(
              padding: const EdgeInsets.all(AppSpacing.lg),
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  minHeight: constraints.maxHeight - (AppSpacing.lg * 2),
                ),
                child: IntrinsicHeight(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const Spacer(),
                      Center(
                        child: ConstrainedBox(
                          key: const Key('welcome-hero-content'),
                          constraints: const BoxConstraints(maxWidth: 360),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            crossAxisAlignment: CrossAxisAlignment.center,
                            children: [
                              Semantics(
                                label: 'NOURA nutrition progress illustration',
                                image: true,
                                child: const _WelcomeMark(),
                              ),
                              const SizedBox(height: AppSpacing.md),
                              Text(
                                'N O U R A',
                                textAlign: TextAlign.center,
                                style: Theme.of(context).textTheme.titleLarge
                                    ?.copyWith(letterSpacing: 3),
                              ),
                              const SizedBox(height: AppSpacing.xl),
                              Text(
                                'Fuel your progress.',
                                textAlign: TextAlign.center,
                                style: Theme.of(context).textTheme.displaySmall
                                    ?.copyWith(fontSize: 42, height: 1.08),
                              ),
                              const SizedBox(height: AppSpacing.md),
                              Text(
                                'Smarter calorie tracking, built around you.',
                                textAlign: TextAlign.center,
                                style: Theme.of(context).textTheme.bodyLarge
                                    ?.copyWith(color: AppColors.textSecondary),
                              ),
                            ],
                          ),
                        ),
                      ),
                      const Spacer(),
                      const SizedBox(height: AppSpacing.xl),
                      NouraPrimaryButton(
                        label: 'Get Started',
                        onPressed: () => context.pushNamed(AppRoutes.goalName),
                      ),
                      const SizedBox(height: AppSpacing.sm),
                      NouraOutlinedButton(
                        label: 'Sign In',
                        onPressed: () =>
                            context.pushNamed(AppRoutes.signInName),
                      ),
                    ],
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}

class _WelcomeMark extends StatelessWidget {
  const _WelcomeMark();

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Container(
        key: const Key('welcome-logo-circle'),
        width: 164,
        height: 164,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          gradient: RadialGradient(
            colors: [
              AppColors.secondaryCyan.withValues(alpha: 0.34),
              AppColors.primary.withValues(alpha: 0.08),
            ],
          ),
          border: Border.all(color: AppColors.primary, width: 2),
          boxShadow: AppShadows.raisedControl,
        ),
        child: const Icon(
          Icons.bolt_rounded,
          size: 72,
          color: AppColors.secondaryCyan,
        ),
      ),
    );
  }
}
