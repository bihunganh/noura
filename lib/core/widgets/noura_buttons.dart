import 'package:flutter/material.dart';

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
      child: FilledButton(
        onPressed: action,
        child: isLoading
            ? const SizedBox.square(
                dimension: 20,
                child: CircularProgressIndicator(strokeWidth: 2),
              )
            : leadingIcon == null
            ? Text(label, textAlign: TextAlign.center)
            : Row(
                mainAxisAlignment: MainAxisAlignment.center,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(leadingIcon),
                  const SizedBox(width: 8),
                  Flexible(child: Text(label, textAlign: TextAlign.center)),
                ],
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
    super.key,
  });

  final String label;
  final VoidCallback? onPressed;
  final IconData? leadingIcon;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      enabled: onPressed != null,
      label: label,
      child: OutlinedButton.icon(
        onPressed: onPressed,
        icon: leadingIcon == null ? const SizedBox.shrink() : Icon(leadingIcon),
        label: Text(label),
      ),
    );
  }
}
