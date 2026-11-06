import 'package:flutter/foundation.dart';

import '../domain/food_diary.dart';
import '../domain/diary_storage_failure.dart';

final class FoodDiaryController extends ChangeNotifier {
  FoodDiaryController(this.repository, {DateTime Function()? clock})
    : clock = clock ?? DateTime.now {
    date = diaryDate(this.clock());
  }

  final DiaryRepository repository;
  final DateTime Function() clock;
  late String date;
  List<DiaryEntry> entries = [];
  bool loading = true;
  bool saving = false;
  String? error;
  int _generation = 0;
  bool _disposed = false;

  FoodNutrition get totals => entries.fold(
    FoodNutrition({for (final key in FoodNutrition.keys) key: '0'}),
    (sum, entry) => sum + entry.nutrition,
  );

  Future<void> load({String? selectedDate}) async {
    if (selectedDate != null) date = selectedDate;
    final generation = ++_generation;
    loading = true;
    error = null;
    entries = [];
    _notify();
    try {
      final result = await repository.list(date);
      if (_disposed || generation != _generation) return;
      entries = List.unmodifiable(result);
    } catch (failure) {
      if (_disposed || generation != _generation) return;
      error = failure is DiaryStorageFailure
          ? failure.message
          : 'Could not load this diary. Retry without changing stored data.';
    }
    if (_disposed || generation != _generation) return;
    loading = false;
    _notify();
  }

  Future<bool> save(DiaryEntry entry, {int? expectedVersion}) => _mutate(
    () => expectedVersion == null
        ? repository.add(entry)
        : repository.update(entry, expectedVersion: expectedVersion),
  );

  Future<bool> remove(DiaryEntry entry) => _mutate(
    () => repository.delete(entry.id, expectedVersion: entry.version),
  );

  Future<bool> _mutate(Future<void> Function() write) async {
    if (_disposed || saving) return false;
    saving = true;
    error = null;
    _notify();
    try {
      await write();
      if (_disposed) return true;
      await load();
      saving = false;
      _notify();
      return true;
    } catch (failure) {
      if (_disposed) return false;
      saving = false;
      error = failure is DiaryStorageFailure
          ? failure.message
          : 'Could not save this change. Your input is kept; retry or reload.';
      _notify();
      return false;
    }
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _generation++;
    super.dispose();
  }
}
