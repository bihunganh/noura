import 'package:flutter/material.dart';

import '../theme/app_tokens.dart';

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
    final action = isLoading ? null : onPressed;
    return Semantics(
      button: true,
      enabled: action != null,
      label: label,
      value: isLoading ? 'Loading' : null,
      child: _PressScale(
        enabled: action != null,
        child: FilledButton(
          onPressed: action,
          child: isLoading
              ? const ExcludeSemantics(
                  child: SizedBox.square(
                    dimension: AppSizes.iconMedium,
                    child: CircularProgressIndicator(strokeWidth: 2.5),
                  ),
                )
              : leadingIcon == null
              ? Text(label, textAlign: TextAlign.center)
              : Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(leadingIcon),
                    const SizedBox(width: AppSpacing.xs),
                    Flexible(child: Text(label, textAlign: TextAlign.center)),
                  ],
                ),
        ),
      ),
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
    final action = isLoading ? null : onPressed;
    return Semantics(
      button: true,
      enabled: action != null,
      label: label,
      value: isLoading ? 'Loading' : null,
      child: _PressScale(
        enabled: action != null,
        child: OutlinedButton(
          onPressed: action,
          child: isLoading
              ? const ExcludeSemantics(
                  child: SizedBox.square(
                    dimension: AppSizes.iconMedium,
                    child: CircularProgressIndicator(strokeWidth: 2.5),
                  ),
                )
              : leadingIcon == null
              ? Text(label, textAlign: TextAlign.center)
              : Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(leadingIcon),
                    const SizedBox(width: AppSpacing.xs),
                    Flexible(child: Text(label, textAlign: TextAlign.center)),
                  ],
                ),
        ),
      ),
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

class _PressScaleState extends State<_PressScale> {
  bool _pressed = false;

  void _setPressed(bool value) {
    if (!widget.enabled || _pressed == value) return;
    setState(() => _pressed = value);
  }

  @override
  Widget build(BuildContext context) {
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    return Listener(
      onPointerDown: (_) => _setPressed(true),
      onPointerUp: (_) => _setPressed(false),
      onPointerCancel: (_) => _setPressed(false),
      child: AnimatedScale(
        scale: _pressed ? 0.985 : 1,
        duration: reduceMotion ? Duration.zero : AppDurations.micro,
        curve: AppMotion.standardCurve,
        child: widget.child,
      ),
    );
  }
}
