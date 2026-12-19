const visibleMealSlots = [1, 2, 3, 0];

/// An old selection may come from a draft or a resumed recipe. Use the
/// canonical snack value only for new writes, never for replayed commands.
int? mealNumberForNewLog(int? number) =>
    number != null && number >= 4 && number <= 8 ? null : number;

/// 0 represents snack in the editor only. Never send it to the server.
int visibleMealSlot(int? number) => mealNumberForNewLog(number) ?? 0;

String mealName(int? number) => switch (visibleMealSlot(number)) {
  0 => 'Bữa phụ',
  1 => 'Bữa sáng',
  2 => 'Bữa trưa',
  3 => 'Bữa tối',
  final other => throw RangeError.value(other),
};

String storedMealName(int? number, {required bool named}) =>
    named || visibleMealSlot(number) == 0
    ? mealName(number)
    : 'Bữa đã ghi · nhóm $number';

int suggestedMeal(DateTime local) => switch (local.hour) {
  >= 5 && < 11 => 1,
  >= 11 && < 15 => 2,
  >= 17 && < 22 => 3,
  _ => 0,
};
