import 'package:flutter/material.dart';

import '../../../core/theme/app_tokens.dart';
import '../domain/meal_names.dart';
import 'm6_1d_food_controls.dart';

IconData mealIcon(int? meal) => switch (meal) {
  1 => Icons.wb_twilight_rounded,
  2 => Icons.wb_sunny_outlined,
  3 => Icons.nightlight_round,
  _ => Icons.apple_outlined,
};

class MealPicker extends StatelessWidget {
  const MealPicker(this.meal, this.onChanged, {super.key});
  final int meal;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) {
    final selected = visibleMealSlot(meal);
    return Wrap(
      spacing: AppSpacing.xs,
      runSpacing: AppSpacing.xs,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        for (final i in visibleMealSlots)
          M61dSelectPill(
            key: Key('meal-choice-$i'),
            icon: mealIcon(i),
            label: mealName(i),
            selected: selected == i,
            onTap: () => onChanged(i),
          ),
      ],
    );
  }
}
