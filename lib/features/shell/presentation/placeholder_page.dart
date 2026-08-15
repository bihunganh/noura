import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../../core/widgets/noura_empty_state.dart';
import '../../../core/widgets/noura_page.dart';

enum PlaceholderDestination { today, diary, progress, profile }

class PlaceholderDestinationPage extends StatelessWidget {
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
  Widget build(BuildContext context) {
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

    return NouraPage(
      title: content.title,
      child: NouraEmptyState(
        icon: content.icon,
        title: '${content.title} foundation ready',
        message: content.message,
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
