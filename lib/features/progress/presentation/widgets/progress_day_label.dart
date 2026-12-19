import 'package:flutter/material.dart';

/// Keep the full date outside the field's single-line floating label.
class ProgressDayLabel extends StatelessWidget {
  const ProgressDayLabel(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 6),
    child: Text(text, style: Theme.of(context).textTheme.labelLarge),
  );
}
