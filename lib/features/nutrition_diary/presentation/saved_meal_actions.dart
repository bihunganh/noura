import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../auth/application/auth_controller.dart';
import '../../auth/domain/auth_models.dart';
import '../../food_logging/domain/food_diary.dart';
import '../application/nutrition_add_controller.dart';
import '../application/nutrition_diary_controller.dart';
import '../data/saved_meal_writer.dart';
import '../domain/meal_names.dart';
import '../domain/nutrition_diary_read.dart';
import '../domain/nutrition_food.dart';

class SavedMealActions extends ConsumerStatefulWidget {
  const SavedMealActions({super.key, required this.entry});
  final NutritionDiarySnapshot entry;
  @override
  ConsumerState<SavedMealActions> createState() => _Actions();
}

class _Actions extends ConsumerState<SavedMealActions> {
  final grams = TextEditingController();
  bool? deleting;
  bool busy = false;
  String? error;
  int? meal;
  NutritionDiarySnapshot get entry => widget.entry;
  int? get oldMeal =>
      entry.meal == NutritionDiaryMeal.snack ? null : entry.meal.index + 1;

  @override
  void dispose() {
    grams.dispose();
    super.dispose();
  }

  void begin(bool? delete) {
    setState(() {
      deleting = delete;
      grams.text = entry.grams.decimal
          .replaceFirst(RegExp(r'\.?0+$'), '')
          .replaceAll('.', ',');
      meal = oldMeal;
      error = null;
    });
  }

  Future<void> submit() async {
    if (busy || deleting == null) return;
    final saved = entry;
    final session = ref.read(authControllerProvider).session;
    final scope = ProviderScope.containerOf(context, listen: false);
    final view = ref.read(nutritionDiaryControllerProvider);
    bool active = true;
    bool sameSession() =>
        scope.exists(nutritionDiaryControllerProvider) &&
        identical(scope.read(authControllerProvider).session, session) &&
        session.status == AuthStatus.signedInComplete &&
        session.userId == saved.ownerId &&
        scope.read(authenticationGatewayProvider).currentSession?.userId ==
            saved.ownerId;
    bool sameDay() =>
        sameSession() &&
        scope.read(nutritionDiaryControllerProvider).date == saved.date;
    // Until dispatch the exact displayed snapshot must still be current.
    // Once sent, a refresh of another row must not swallow this receipt.
    bool current() =>
        active &&
        sameDay() &&
        identical(scope.read(nutritionDiaryControllerProvider), view) &&
        view.day?.groups[saved.meal]?.contains(saved) == true;
    if (!current()) return;
    final source = ref.read(nutritionDiarySourceProvider)?.call();
    if (source is! SavedMealSource) {
      setState(() => error = 'Không thể cập nhật nhật ký lúc này.');
      return;
    }
    MealEdit? edit;
    if (!deleting!) {
      try {
        final amount = FoodAmount.grams(grams.text.trim().replaceAll(',', '.'));
        if (amount.units == saved.grams.units && meal == oldMeal) {
          setState(() => error = 'Chưa có thay đổi.');
          return;
        }
        edit = (grams: amount, meal: meal);
      } on FormatException {
        setState(
          () => error =
              'Nhập khối lượng trên 0 đến 5.000 g, tối đa 4 số thập phân.',
        );
        return;
      }
    }
    FocusScope.of(context).unfocus();
    setState(() {
      busy = true;
      error = null;
    });
    String message;
    try {
      final send = (source as SavedMealSource).mealWriter.change(
        saved,
        edit,
        current,
      );
      await send
          .then((_) {
            // A timeout ends permission to dispatch, not a write already in flight.
            // Reconcile a late confirmed write without submitting it again.
            if (!active && sameDay()) {
              unawaited(
                scope.read(nutritionDiaryControllerProvider.notifier).reload(),
              );
            }
          })
          .timeout(const Duration(seconds: 20));
      if (!sameSession()) return;
      final number = edit?.meal;
      if (number != null && number != oldMeal) {
        final store = scope.read(nutritionPendingStoreProvider);
        if (store is MealLabelIndex) {
          try {
            await (store as MealLabelIndex)
                .markNamed(
                  mealDigest(saved.ownerId, saved.id, saved.date, number),
                )
                .timeout(const Duration(seconds: 2));
          } catch (_) {
            /* Local display metadata never warrants resubmitting a write. */
          }
        }
      }
      message = edit == null ? 'Đã xóa món khỏi nhật ký.' : 'Đã cập nhật món.';
    } on MealSourceChanged {
      message =
          'Bản ghi hoặc món gốc đã đổi hay không còn khả dụng. Chưa áp dụng thay đổi.';
    } catch (_) {
      message =
          'Chưa xác nhận được thay đổi. Kiểm tra lại nhật ký trước khi thử tiếp.';
    } finally {
      active = false;
      if (mounted) setState(() => busy = false);
    }
    if (!sameDay()) return;
    if (mounted) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(message)));
    }
    unawaited(scope.read(nutritionDiaryControllerProvider.notifier).reload());
  }

  @override
  Widget build(BuildContext context) {
    final danger = Theme.of(context).colorScheme.error;
    if (deleting == null) {
      return Wrap(
        spacing: 8,
        children: [
          TextButton.icon(
            onPressed: () => begin(false),
            icon: const Icon(Icons.edit_outlined),
            label: const Text('Sửa'),
          ),
          TextButton.icon(
            onPressed: () => begin(true),
            style: TextButton.styleFrom(foregroundColor: danger),
            icon: const Icon(Icons.delete_outline),
            label: const Text('Xóa'),
          ),
        ],
      );
    }
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (deleting!)
            Text('Xóa ${entry.foodName} khỏi nhật ký? Không thể hoàn tác.')
          else ...[
            TextField(
              key: const Key('diary-edit-grams'),
              controller: grams,
              enabled: !busy,
              decoration: const InputDecoration(labelText: 'Khối lượng (g)'),
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
            ),
            DropdownButton<int>(
              isExpanded: true,
              value: meal == oldMeal ? -1 : meal ?? 0,
              items: [
                const DropdownMenuItem(
                  value: -1,
                  child: Text('Giữ nguyên bữa'),
                ),
                for (final n in visibleMealSlots)
                  if (n != visibleMealSlot(oldMeal))
                    DropdownMenuItem(value: n, child: Text(mealName(n))),
              ],
              onChanged: busy
                  ? null
                  : (v) => setState(
                      () => meal = v == -1
                          ? oldMeal
                          : v == 0
                          ? null
                          : v,
                    ),
            ),
          ],
          if (error != null)
            Semantics(
              liveRegion: true,
              child: Text(error!, style: TextStyle(color: danger)),
            ),
          Wrap(
            spacing: 8,
            children: [
              TextButton(
                onPressed: busy ? null : () => begin(null),
                child: const Text('Hủy'),
              ),
              FilledButton(
                key: const Key('diary-change-confirm'),
                style: deleting!
                    ? FilledButton.styleFrom(
                        backgroundColor: danger,
                        foregroundColor: Theme.of(context).colorScheme.onError,
                      )
                    : null,
                onPressed: busy ? null : submit,
                child: Text(
                  busy
                      ? 'Đang xử lý…'
                      : deleting!
                      ? 'Xóa món'
                      : 'Lưu thay đổi',
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
