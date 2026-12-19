import 'package:flutter/foundation.dart' show kIsWeb, defaultTargetPlatform;
import 'quick_add_sheet.dart';
import 'noura_responsive_frame.dart';
import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../workout/planner/binding.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';

import '../../../app/router/app_routes.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_tokens.dart';

class AppShell extends ConsumerStatefulWidget {
  const AppShell({
    required this.navigationShell,
    this.restricted = false,
    super.key,
  });
  final bool restricted;

  final StatefulNavigationShell navigationShell;

  @override
  ConsumerState<AppShell> createState() => _AppShellState();
}

class _AppShellState extends ConsumerState<AppShell>
    with SingleTickerProviderStateMixin {
  static const _navigationToBranch = [0, 1, -1, 2, 3];
  static const _branchToNavigation = [0, 1, 3, 4];
  late final AnimationController _controller;
  late final CurvedAnimation _curved;
  late int _previousIndex;
  bool _pushingAdd = false;
  static const _reminder = MethodChannel('noura/m6/training');
  Future<void> _destination() async {
    try {
      final destination = await _reminder.invokeMethod<String>('consume');
      if (!mounted ||
          destination == null ||
          widget.restricted ||
          !ModalRoute.of(context)!.isCurrent ||
          ref.read(planBookProvider)?.active != true) {
        return;
      }
      await context.pushNamed<void>(
        AppRoutes.workoutName,
        queryParameters: destination == 'calendar'
            ? const {'view': 'calendar'}
            : const {},
      );
    } on PlatformException {
      return;
    } on MissingPluginException {
      return;
    }
  }

  @override
  void initState() {
    super.initState();
    _reminder.setMethodCallHandler((call) async {
      if (call.method == 'open') await _destination();
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _destination();
    });
    _previousIndex = widget.navigationShell.currentIndex;
    _controller = AnimationController(
      vsync: this,
      duration: AppDurations.screen,
      value: 1,
    );
    _curved = CurvedAnimation(
      parent: _controller,
      curve: AppMotion.standardCurve,
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context) && _controller.isAnimating) {
      _controller.value = 1;
    }
  }

  @override
  void didUpdateWidget(covariant AppShell oldWidget) {
    super.didUpdateWidget(oldWidget);
    final nextIndex = widget.navigationShell.currentIndex;
    if (nextIndex != _previousIndex) {
      _previousIndex = nextIndex;
      if (MediaQuery.disableAnimationsOf(context)) {
        _controller.value = 1;
      } else {
        _controller.forward(from: 0);
      }
    }
  }

  @override
  void dispose() {
    _reminder.setMethodCallHandler(null);
    _curved.dispose();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    return Scaffold(
      // The frame supplies the same opaque background during the tab fade.
      backgroundColor:
          context.findAncestorWidgetOfExactType<NouraResponsiveFrame>() == null
          ? null
          : Colors.transparent,
      body: AnimatedBuilder(
        key: const Key('tab-body-transition'),
        animation: _curved,
        child: widget.navigationShell,
        builder: (context, child) {
          final value = reduceMotion ? 1.0 : _curved.value;
          return Opacity(
            opacity: 0.88 + (0.12 * value),
            child: Transform.translate(
              offset: Offset(0, 6 * (1 - value)),
              child: child,
            ),
          );
        },
      ),
      // NavigationBar provides its own bottom SafeArea and includes the
      // device inset in its total height.
      bottomNavigationBar: DecoratedBox(
        decoration: BoxDecoration(
          border: Border(top: BorderSide(color: AppColors.of(context).divider)),
          boxShadow: AppShadows.surface,
        ),
        child: NavigationBar(
          key: const Key('app-navigation-bar'),
          height:
              MediaQuery.sizeOf(context).width < 380 ||
                  MediaQuery.textScalerOf(context).scale(1) > 1.15
              ? 88
              : null,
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
              label: 'Hôm nay',
            ),
            NavigationDestination(
              icon: Icon(Icons.menu_book_outlined),
              selectedIcon: Icon(Icons.menu_book_rounded),
              label: 'Nhật ký',
            ),
            NavigationDestination(
              key: ValueKey('add-navigation-destination'),
              icon: _AddDestinationIcon(),
              selectedIcon: _AddDestinationIcon(),
              label: 'Thêm',
              tooltip: 'Thêm nhanh',
            ),
            NavigationDestination(
              icon: Icon(Icons.show_chart_rounded),
              selectedIcon: Icon(Icons.show_chart_rounded),
              label: 'Tiến trình',
            ),
            NavigationDestination(
              icon: Icon(Icons.person_outline_rounded),
              selectedIcon: Icon(Icons.person_rounded),
              label: 'Hồ sơ',
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _openQuickAdd() async {
    try {
      final action = await showQuickAdd(
        context,
        restricted: widget.restricted,
        android: !kIsWeb && defaultTargetPlatform == TargetPlatform.android,
      );
      if (!mounted || action == null) return;
      HapticFeedback.selectionClick();
      switch (action) {
        case QuickAction.workout:
        case QuickAction.calendar:
        case QuickAction.plans:
        case QuickAction.exercises:
          await context.pushNamed<void>(
            AppRoutes.workoutName,
            queryParameters: action == QuickAction.workout
                ? const {}
                : {'view': action.name},
          );
        case QuickAction.daily:
        case QuickAction.photos:
        case QuickAction.comparison:
        case QuickAction.phases:
          context.goNamed(
            AppRoutes.progressName,
            queryParameters: {'section': action.name},
            extra: DateTime.now().microsecondsSinceEpoch,
          );
        case QuickAction.review:
          await context.pushNamed<void>(AppRoutes.reviewName);
        default:
          await context.pushNamed<void>(AppRoutes.addName, extra: action.name);
      }
    } finally {
      _pushingAdd = false;
    }
  }

  void _selectDestination(BuildContext context, int navigationIndex) {
    final branchIndex = _navigationToBranch[navigationIndex];
    if (branchIndex == -1) {
      if (_pushingAdd) return;
      _pushingAdd = true;
      HapticFeedback.lightImpact();
      _openQuickAdd();
      return;
    }

    if (branchIndex != widget.navigationShell.currentIndex) {
      HapticFeedback.selectionClick();
    }
    widget.navigationShell.goBranch(
      branchIndex,
      initialLocation: branchIndex == widget.navigationShell.currentIndex,
    );
  }
}

class _AddDestinationIcon extends StatefulWidget {
  const _AddDestinationIcon();

  @override
  State<_AddDestinationIcon> createState() => _AddDestinationIconState();
}

class _AddDestinationIconState extends State<_AddDestinationIcon>
    with SingleTickerProviderStateMixin {
  static const _pressedScale = 0.93;
  static const _releaseSpring = SpringDescription(
    mass: 1,
    stiffness: 520,
    damping: 32,
  );

  late final AnimationController _controller;
  bool _pressed = false;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      value: 1,
      lowerBound: 0.88,
      upperBound: 1.06,
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context) && _controller.value != 1) {
      _pressed = false;
      _controller.value = 1;
    }
  }

  void _pressDown() {
    if (_pressed) return;
    _pressed = true;
    if (MediaQuery.disableAnimationsOf(context)) {
      _controller.value = 1;
      return;
    }
    _controller.animateTo(
      _pressedScale,
      duration: const Duration(milliseconds: 85),
      curve: AppMotion.standardCurve,
    );
  }

  void _release() {
    if (!_pressed && _controller.value == 1) return;
    _pressed = false;
    if (MediaQuery.disableAnimationsOf(context)) {
      _controller.value = 1;
      return;
    }
    _controller.animateWith(
      SpringSimulation(_releaseSpring, _controller.value, 1, 0),
    );
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // NavigationDestination owns the button semantics & tap action.
    return Semantics(
      label: 'Thêm nhanh',
      excludeSemantics: true,
      child: Listener(
        behavior: HitTestBehavior.translucent,
        onPointerDown: (_) => _pressDown(),
        onPointerUp: (_) => _release(),
        onPointerCancel: (_) => _release(),
        child: SizedBox.square(
          dimension: AppSizes.iconStandard,
          child: OverflowBox(
            maxWidth: AppSizes.touchTarget,
            maxHeight: AppSizes.touchTarget,
            child: Transform.translate(
              offset: const Offset(0, -AppSpacing.sm),
              child: ScaleTransition(
                scale: _controller,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: AppColors.of(context).primary,
                    borderRadius: BorderRadius.all(Radius.circular(17)),
                    boxShadow: AppShadows.raisedControl,
                  ),
                  child: SizedBox.square(
                    dimension: AppSizes.touchTarget,
                    child: Icon(
                      Icons.add_rounded,
                      size: 30,
                      color: AppColors.of(context).onPrimary,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
