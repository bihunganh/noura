import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../../app/router/app_routes.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_tokens.dart';

class AppShell extends StatefulWidget {
  const AppShell({required this.navigationShell, super.key});

  final StatefulNavigationShell navigationShell;

  @override
  State<AppShell> createState() => _AppShellState();
}

class _AppShellState extends State<AppShell>
    with SingleTickerProviderStateMixin {
  static const _navigationToBranch = [0, 1, -1, 2, 3];
  static const _branchToNavigation = [0, 1, 3, 4];
  late final AnimationController _controller;
  late int _previousIndex;

  @override
  void initState() {
    super.initState();
    _previousIndex = widget.navigationShell.currentIndex;
    _controller = AnimationController(
      vsync: this,
      duration: AppDurations.screen,
      value: 1,
    );
  }

  @override
  void didUpdateWidget(covariant AppShell oldWidget) {
    super.didUpdateWidget(oldWidget);
    final nextIndex = widget.navigationShell.currentIndex;
    if (nextIndex != _previousIndex) {
      _previousIndex = nextIndex;
      _controller.forward(from: 0);
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    return Scaffold(
      body: AnimatedBuilder(
        key: const Key('tab-body-transition'),
        animation: _controller,
        child: widget.navigationShell,
        builder: (context, child) {
          final value = reduceMotion
              ? 1.0
              : CurvedAnimation(
                  parent: _controller,
                  curve: AppMotion.standardCurve,
                ).value;
          return Opacity(
            opacity: 0.88 + (0.12 * value),
            child: Transform.translate(
              offset: Offset(0, 8 * (1 - value)),
              child: child,
            ),
          );
        },
      ),
      // NavigationBar provides its own bottom SafeArea and includes the
      // device inset in its total height.
      bottomNavigationBar: DecoratedBox(
        decoration: const BoxDecoration(
          border: Border(top: BorderSide(color: AppColors.divider)),
          boxShadow: AppShadows.surface,
        ),
        child: NavigationBar(
          key: const Key('app-navigation-bar'),
          animationDuration: reduceMotion
              ? Duration.zero
              : AppDurations.selection,
          selectedIndex:
              _branchToNavigation[widget.navigationShell.currentIndex],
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
      ),
    );
  }

  void _selectDestination(BuildContext context, int navigationIndex) {
    final branchIndex = _navigationToBranch[navigationIndex];
    if (branchIndex == -1) {
      context.pushNamed(AppRoutes.addName);
      return;
    }

    widget.navigationShell.goBranch(
      branchIndex,
      initialLocation: branchIndex == widget.navigationShell.currentIndex,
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
