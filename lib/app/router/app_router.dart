import 'package:flutter/widgets.dart';
import 'package:go_router/go_router.dart';

import '../../features/onboarding/domain/onboarding_profile.dart';
import '../../features/onboarding/presentation/activity_level_page.dart';
import '../../features/onboarding/presentation/body_details_page.dart';
import '../../features/onboarding/presentation/daily_plan_page.dart';
import '../../features/onboarding/presentation/email_auth_pages.dart';
import '../../features/onboarding/presentation/goal_page.dart';
import '../../features/onboarding/presentation/welcome_page.dart';
import '../../features/shell/presentation/app_shell.dart';
import '../../features/shell/presentation/placeholder_page.dart';
import 'app_routes.dart';

GoRouter createAppRouter({
  String initialLocation = AppRoutes.welcomePath,
  OnboardingProfile Function()? readOnboarding,
}) {
  OnboardingProfile currentProfile() =>
      readOnboarding?.call() ?? OnboardingProfile();

  return GoRouter(
    navigatorKey: _rootNavigatorKey,
    initialLocation: initialLocation,
    routes: [
      GoRoute(
        name: AppRoutes.welcomeName,
        path: AppRoutes.welcomePath,
        builder: (context, state) => const WelcomePage(),
      ),
      GoRoute(
        name: AppRoutes.goalName,
        path: AppRoutes.goalPath,
        builder: (context, state) => const GoalPage(),
      ),
      GoRoute(
        name: AppRoutes.bodyName,
        path: AppRoutes.bodyPath,
        redirect: (context, state) =>
            !currentProfile().hasValidGoal ? AppRoutes.goalPath : null,
        builder: (context, state) => const BodyDetailsPage(),
      ),
      GoRoute(
        name: AppRoutes.activityName,
        path: AppRoutes.activityPath,
        redirect: (context, state) {
          final profile = currentProfile();
          if (!profile.hasValidGoal) return AppRoutes.goalPath;
          if (!profile.hasValidBodyDetails) return AppRoutes.bodyPath;
          return null;
        },
        builder: (context, state) => const ActivityLevelPage(),
      ),
      GoRoute(
        name: AppRoutes.planName,
        path: AppRoutes.planPath,
        redirect: (context, state) {
          final profile = currentProfile();
          if (profile.dailyPlan == null) {
            return switch (profile.earliestIncompleteStep) {
              OnboardingStep.goal => AppRoutes.goalPath,
              OnboardingStep.body => AppRoutes.bodyPath,
              OnboardingStep.activity => AppRoutes.activityPath,
              OnboardingStep.plan => AppRoutes.activityPath,
            };
          }
          return null;
        },
        builder: (context, state) => const DailyPlanPage(),
      ),
      GoRoute(
        name: AppRoutes.signUpName,
        path: AppRoutes.signUpPath,
        builder: (context, state) => const EmailSignUpPage(),
      ),
      GoRoute(
        name: AppRoutes.signInName,
        path: AppRoutes.signInPath,
        builder: (context, state) => const EmailSignInPage(),
      ),
      StatefulShellRoute.indexedStack(
        builder: (context, state, navigationShell) {
          return AppShell(navigationShell: navigationShell);
        },
        branches: [
          StatefulShellBranch(
            routes: [
              GoRoute(
                name: AppRoutes.todayName,
                path: AppRoutes.todayPath,
                pageBuilder: (context, state) => const NoTransitionPage(
                  child: PlaceholderDestinationPage.today(),
                ),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                name: AppRoutes.diaryName,
                path: AppRoutes.diaryPath,
                pageBuilder: (context, state) => const NoTransitionPage(
                  child: PlaceholderDestinationPage.diary(),
                ),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                name: AppRoutes.progressName,
                path: AppRoutes.progressPath,
                pageBuilder: (context, state) => const NoTransitionPage(
                  child: PlaceholderDestinationPage.progress(),
                ),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                name: AppRoutes.profileName,
                path: AppRoutes.profilePath,
                pageBuilder: (context, state) => const NoTransitionPage(
                  child: PlaceholderDestinationPage.profile(),
                ),
              ),
            ],
          ),
        ],
      ),
      GoRoute(
        name: AppRoutes.addName,
        path: AppRoutes.addPath,
        parentNavigatorKey: _rootNavigatorKey,
        builder: (context, state) => const AddPlaceholderPage(),
      ),
    ],
  );
}

final _rootNavigatorKey = GlobalKey<NavigatorState>(debugLabel: 'root');
