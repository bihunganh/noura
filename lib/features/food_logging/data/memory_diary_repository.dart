import '../domain/food_diary.dart';

/// Prototype A only. Never implies restart persistence or backend security.
final class MemoryDiaryRepository implements DiaryRepository {
  MemoryDiaryRepository(this.ownerId, {DateTime Function()? clock})
    : clock = clock ?? DateTime.now;

  @override
  final String ownerId;
  final DateTime Function() clock;
  final Map<String, DiaryEntry> _entries = {};

  @override
  Future<List<DiaryEntry>> list(String date) async =>
      _entries.values.where((entry) => entry.date == date).toList()
        ..sort((a, b) => a.createdAt.compareTo(b.createdAt));

  @override
  Future<void> add(DiaryEntry entry) async {
    if (entry.ownerId != ownerId || entry.version != 1) {
      throw StateError('Owner/version mismatch.');
    }
    validateDiaryDate(entry.date, clock());
    if (_entries.containsKey(entry.id)) {
      if (_entries[entry.id]!.toJson().toString() ==
          entry.toJson().toString()) {
        return;
      }
      throw StateError('Conflicting retry.');
    }
    _entries[entry.id] = entry;
  }

  @override
  Future<void> update(DiaryEntry entry, {required int expectedVersion}) async {
    final old = _entries[entry.id];
    if (old == null ||
        old.version != expectedVersion ||
        entry.ownerId != ownerId ||
        entry.version != expectedVersion + 1 ||
        old.food.toJson().toString() != entry.food.toJson().toString() ||
        old.createdAt != entry.createdAt) {
      throw StateError('Entry changed. Reload the diary.');
    }
    validateDiaryDate(entry.date, clock(), existingDate: old.date);
    _entries[entry.id] = entry;
  }

  @override
  Future<void> delete(String id, {required int expectedVersion}) async {
    final old = _entries[id];
    if (old == null) return;
    if (old.version != expectedVersion) {
      throw StateError('Entry changed. Reload.');
    }
    _entries.remove(id);
  }
}
