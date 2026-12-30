import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/widgets/noura_empty_state.dart';
import '../../../core/widgets/noura_page.dart';
import '../../../app/router/app_routes.dart';
import '../../auth/application/auth_controller.dart';
import '../../today/domain/day_greeting.dart';

enum PlaceholderDestination { today, diary, progress, profile }

class PlaceholderDestinationPage extends ConsumerWidget {
  const PlaceholderDestinationPage.today({super.key})
    : destination = PlaceholderDestination.today;

  const PlaceholderDestinationPage.diary({super.key})
    : destination = PlaceholderDestination.diary;

  const PlaceholderDestinationPage.progress({super.key})
    : destination = PlaceholderDestination.progress;

  const PlaceholderDestinationPage.profile({super.key})
    : destination = PlaceholderDestination.profile;

  final PlaceholderDestination destination;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final content = switch (destination) {
      PlaceholderDestination.today => const (
        title: 'Today',
        icon: Icons.home_rounded,
        message: 'Your daily dashboard will be built in Milestone 3.',
      ),
      PlaceholderDestination.diary => const (
        title: 'Diary',
        icon: Icons.calendar_today_rounded,
        message: 'Your daily meal entries will appear here.',
      ),
      PlaceholderDestination.progress => const (
        title: 'Progress',
        icon: Icons.bar_chart_rounded,
        message: 'Your nutrition and weight trends will appear here.',
      ),
      PlaceholderDestination.profile => const (
        title: 'Profile',
        icon: Icons.person_rounded,
        message: 'Your profile and settings will be available here.',
      ),
    };

    final auth = ref.watch(authControllerProvider);
    final pageTitle = destination == PlaceholderDestination.today
        ? dayGreeting(
            localTime: DateTime.now(),
            nickname: auth.session.nickname,
          )
        : content.title;

    return NouraPage(
      title: pageTitle,
      child: NouraEmptyState(
        icon: content.icon,
        title: '${content.title} foundation ready',
        message: content.message,
        action: destination == PlaceholderDestination.profile
            ? Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  OutlinedButton.icon(
                    onPressed: () => context.pushNamed(AppRoutes.workoutName),
                    icon: const Icon(Icons.fitness_center),
                    label: const Text('Tập luyện'),
                  ),
                  OutlinedButton.icon(
                    key: const Key('profile-sign-out'),
                    onPressed: auth.isSubmitting
                        ? null
                        : () async {
                            final success = await ref
                                .read(authControllerProvider.notifier)
                                .signOut();
                            if (context.mounted && success) {
                              context.goNamed(AppRoutes.welcomeName);
                            }
                          },
                    icon: const Icon(Icons.logout_rounded),
                    label: const Text('Sign Out'),
                  ),
                ],
              )
            : null,
      ),
    );
  }
}

class AddPlaceholderPage extends StatelessWidget {
  const AddPlaceholderPage({super.key});

  @override
  Widget build(BuildContext context) {
    return NouraPage(
      title: 'Add food',
      showBackButton: true,
      child: NouraEmptyState(
        icon: Icons.add_circle_outline_rounded,
        title: 'Add food foundation ready',
        message:
            'Food search, meal capture, and quick add are intentionally '
            'deferred to later milestones.',
        action: OutlinedButton(
          onPressed: context.pop,
          child: const Text('Back to app'),
        ),
      ),
    );
  }
}
