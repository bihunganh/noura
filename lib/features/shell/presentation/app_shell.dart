import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../../app/router/app_routes.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_tokens.dart';

class AppShell extends StatelessWidget {
  const AppShell({required this.navigationShell, super.key});

  final StatefulNavigationShell navigationShell;

  static const _navigationToBranch = [0, 1, -1, 2, 3];
  static const _branchToNavigation = [0, 1, 3, 4];

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: navigationShell,
      // NavigationBar provides its own bottom SafeArea and includes the
      // device inset in its total height.
      bottomNavigationBar: NavigationBar(
        selectedIndex: _branchToNavigation[navigationShell.currentIndex],
        onDestinationSelected: (index) => _selectDestination(context, index),
        destinations: const [
          NavigationDestination(
            icon: Icon(Icons.home_outlined),
            selectedIcon: Icon(Icons.home_rounded),
            label: 'Today',
          ),
          NavigationDestination(
            icon: Icon(Icons.calendar_today_outlined),
            selectedIcon: Icon(Icons.calendar_today_rounded),
            label: 'Diary',
          ),
          NavigationDestination(
            key: ValueKey('add-navigation-destination'),
            icon: _AddDestinationIcon(),
            selectedIcon: _AddDestinationIcon(),
            label: 'Add',
          ),
          NavigationDestination(
            icon: Icon(Icons.bar_chart_outlined),
            selectedIcon: Icon(Icons.bar_chart_rounded),
            label: 'Progress',
          ),
          NavigationDestination(
            icon: Icon(Icons.person_outline_rounded),
            selectedIcon: Icon(Icons.person_rounded),
            label: 'Profile',
          ),
        ],
      ),
    );
  }

  void _selectDestination(BuildContext context, int navigationIndex) {
    final branchIndex = _navigationToBranch[navigationIndex];
    if (branchIndex == -1) {
      context.pushNamed(AppRoutes.addName);
      return;
    }

    navigationShell.goBranch(
      branchIndex,
      initialLocation: branchIndex == navigationShell.currentIndex,
    );
  }
}

class _AddDestinationIcon extends StatelessWidget {
  const _AddDestinationIcon();

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: 'Add food',
      button: true,
      child: SizedBox.square(
        dimension: AppSizes.iconStandard,
        child: OverflowBox(
          maxWidth: AppSizes.touchTarget,
          maxHeight: AppSizes.touchTarget,
          child: Transform.translate(
            offset: const Offset(0, -AppSpacing.sm),
            child: Container(
              width: AppSizes.touchTarget,
              height: AppSizes.touchTarget,
              decoration: const BoxDecoration(
                color: AppColors.primary,
                shape: BoxShape.circle,
                boxShadow: AppShadows.raisedControl,
              ),
              child: const Icon(Icons.add_rounded, color: Colors.white),
            ),
          ),
        ),
      ),
    );
  }
}
