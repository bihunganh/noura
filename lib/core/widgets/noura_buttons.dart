import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';
import 'package:flutter/services.dart';

import '../theme/app_colors.dart';
import '../theme/app_tokens.dart';
import 'noura_wrap_text.dart';

class NouraPrimaryButton extends StatelessWidget {
  const NouraPrimaryButton({
    required this.label,
    required this.onPressed,
    this.leadingIcon,
    this.isLoading = false,
    super.key,
  });

  final String label;
  final VoidCallback? onPressed;
  final IconData? leadingIcon;
  final bool isLoading;

  @override
  Widget build(BuildContext context) {
    return _NouraActionButton(
      label: label,
      onPressed: onPressed,
      leadingIcon: leadingIcon,
      isLoading: isLoading,
      isPrimary: true,
    );
  }
}

class NouraOutlinedButton extends StatelessWidget {
  const NouraOutlinedButton({
    required this.label,
    required this.onPressed,
    this.leadingIcon,
    this.isLoading = false,
    super.key,
  });

  final String label;
  final VoidCallback? onPressed;
  final IconData? leadingIcon;
  final bool isLoading;

  @override
  Widget build(BuildContext context) {
    return _NouraActionButton(
      label: label,
      onPressed: onPressed,
      leadingIcon: leadingIcon,
      isLoading: isLoading,
      isPrimary: false,
    );
  }
}

class _NouraActionButton extends StatefulWidget {
  const _NouraActionButton({
    required this.label,
    required this.onPressed,
    required this.leadingIcon,
    required this.isLoading,
    required this.isPrimary,
  });

  final String label;
  final VoidCallback? onPressed;
  final IconData? leadingIcon;
  final bool isLoading;
  final bool isPrimary;

  @override
  State<_NouraActionButton> createState() => _NouraActionButtonState();
}

class _NouraActionButtonState extends State<_NouraActionButton> {
  bool _dispatching = false;
  bool _focused = false;

  void _handlePressed() {
    final callback = widget.onPressed;
    if (widget.isLoading || callback == null || _dispatching) return;
    _dispatching = true;
    try {
      callback();
    } finally {
      _dispatching = false;
    }
  }

  void _handleFocusChange(bool focused) {
    if (_focused == focused) return;
    setState(() => _focused = focused);
  }

  @override
  Widget build(BuildContext context) {
    final enabled = !widget.isLoading && widget.onPressed != null;
    final action = enabled ? _handlePressed : null;
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    final spinnerColor = widget.isPrimary
        ? AppColors.of(context).primary.withValues(alpha: 0.78)
        : AppColors.of(context).primary.withValues(alpha: 0.72);

    final content = AnimatedSwitcher(
      duration: reduceMotion ? Duration.zero : AppDurations.micro,
      switchInCurve: AppMotion.standardCurve,
      switchOutCurve: Curves.easeIn,
      transitionBuilder: (child, animation) =>
          FadeTransition(opacity: animation, child: child),
      child: widget.isLoading
          ? SizedBox.square(
              key: const ValueKey('button-loading'),
              dimension: AppSizes.iconMedium,
              child: CircularProgressIndicator(
                strokeWidth: 2.5,
                strokeCap: StrokeCap.round,
                color: spinnerColor,
              ),
            )
          : KeyedSubtree(
              key: const ValueKey('button-label'),
              child: widget.leadingIcon == null
                  ? NouraWrapText(
                      widget.label,
                      textAlign: TextAlign.center,
                      softWrap: true,
                    )
                  : Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(widget.leadingIcon),
                        const SizedBox(width: AppSpacing.xs),
                        Flexible(
                          child: NouraWrapText(
                            widget.label,
                            textAlign: TextAlign.center,
                            softWrap: true,
                          ),
                        ),
                      ],
                    ),
            ),
    );

    final button = widget.isPrimary
        ? FilledButton(
            onPressed: action,
            onFocusChange: _handleFocusChange,
            child: content,
          )
        : OutlinedButton(
            onPressed: action,
            onFocusChange: _handleFocusChange,
            child: content,
          );

    return Semantics(
      container: true,
      button: true,
      enabled: enabled,
      focusable: enabled,
      focused: enabled && _focused,
      label: widget.label,
      value: widget.isLoading ? 'Đang tải' : null,
      onTap: action,
      excludeSemantics: true,
      child: _PressScale(enabled: enabled, child: button),
    );
  }
}

class _PressScale extends StatefulWidget {
  const _PressScale({required this.enabled, required this.child});

  final bool enabled;
  final Widget child;

  @override
  State<_PressScale> createState() => _PressScaleState();
}

class _PressScaleState extends State<_PressScale>
    with SingleTickerProviderStateMixin {
  static const _pressedScale = 0.97;
  static const _releaseSpring = SpringDescription(
    mass: 1,
    stiffness: 520,
    damping: 34,
  );

  late final AnimationController _controller;
  bool _pressed = false;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      value: 1,
      lowerBound: 0.94,
      upperBound: 1.04,
    );
  }

  @override
  void didUpdateWidget(covariant _PressScale oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!widget.enabled && _pressed) {
      _release(immediate: true);
    }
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
    if (!widget.enabled || _pressed) return;
    _pressed = true;
    HapticFeedback.lightImpact();
    if (MediaQuery.disableAnimationsOf(context)) {
      _controller.value = 1;
      return;
    }
    _controller.animateTo(
      _pressedScale,
      duration: const Duration(milliseconds: 90),
      curve: AppMotion.standardCurve,
    );
  }

  void _release({bool immediate = false}) {
    if (!_pressed && _controller.value == 1) return;
    _pressed = false;
    if (immediate || MediaQuery.disableAnimationsOf(context)) {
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
    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: (_) => _pressDown(),
      onPointerUp: (_) => _release(),
      onPointerCancel: (_) => _release(),
      child: ScaleTransition(scale: _controller, child: widget.child),
    );
  }
}
