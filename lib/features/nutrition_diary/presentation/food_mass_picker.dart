import 'package:flutter/material.dart';

import '../../food_logging/domain/food_diary.dart';
import 'gram_ruler.dart';

/// A preset is an explicit gram choice, never an automatic portion estimate.
class FoodMassPicker extends StatelessWidget {
  const FoodMassPicker({
    required this.fieldKey,
    required this.controller,
    required this.onChanged,
    super.key,
  });

  final Key fieldKey;
  final TextEditingController controller;
  final VoidCallback onChanged;

  @override
  Widget build(BuildContext context) {
    final text = controller.text.trim().replaceAll(',', '.');
    FoodAmount? mass;
    if (text.isNotEmpty) {
      try {
        mass = FoodAmount.grams(text);
      } on FormatException {
        // Keep input intact for correction. GramRuler displays the error.
      }
    }
    return Column(
      children: [
        GramRuler(
          fieldKey: fieldKey,
          controller: controller,
          invalid: text.isNotEmpty && mass == null,
          onChanged: onChanged,
        ),
        Wrap(
          alignment: WrapAlignment.center,
          spacing: 6,
          children: [
            for (final grams in [
              50,
              if (controller.text.isNotEmpty) 100,
              150,
              250,
            ])
              ChoiceChip(
                key: Key('mass-preset-$grams'),
                selected: mass?.units == BigInt.from(grams * 10000),
                showCheckmark: false,
                label: Text('$grams g'),
                onSelected: (_) {
                  FocusScope.of(context).unfocus();
                  controller.text = grams.toString();
                  onChanged();
                },
              ),
          ],
        ),
      ],
    );
  }
}
