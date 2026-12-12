import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../domain/nutrition_diary_read.dart';
import 'nutrition_diary_reader.dart';

/// One source per controller load. Logical pages share one complete HTTP
/// response, so concurrent edits cannot mix different remote page versions.
/// A server row cap or missing exact count fails closed, never a partial total.
final class SupabaseNutritionDiarySource implements NutritionDiaryPageSource {
  SupabaseNutritionDiarySource(this._client);

  static const maxRows =
      NutritionDiaryReader.pageSize * NutritionDiaryReader.maxPages;
  static const _projection =
      'id,user_id,diary_date,meal_kind,meal_number,quantity_grams::text,'
      'food_name_snapshot,calories_snapshot::text,'
      'carbohydrate_snapshot::text,protein_snapshot::text,fat_snapshot::text';

  final SupabaseClient _client;
  String? _owner;
  String? _date;
  Session? _authSession;
  Future<List<Map<String, Object?>>>? _snapshot;
  bool _forReview = false;
  late int _exactCount;
  late String _revision;
  late DateTime _observed;

  /// Starts exactly one day read. Later logical pages reuse this same response.
  Future<
    ({int count, String revision, DateTime observed, bool Function() current})
  >
  captureDay(String owner, String date) async {
    if (_snapshot != null) throw StateError('Day source already used.');
    _forReview = true;
    await readPage(ownerId: owner, date: date, offset: 0, limit: 1);
    _requireSession(owner);
    return (
      count: _exactCount,
      revision: _revision,
      observed: _observed,
      current: () {
        _requireSession(owner);
        return true;
      },
    );
  }

  @override
  Future<NutritionDiaryPage> readPage({
    required String ownerId,
    required String date,
    required int offset,
    required int limit,
  }) async {
    validateNutritionDiaryReadDate(date);
    if (offset < 0 || limit < 1 || limit > NutritionDiaryReader.pageSize) {
      throw const NutritionDiaryReadFailure(
        NutritionDiaryReadFailureReason.invalidPage,
      );
    }
    if (_snapshot == null) {
      if (offset != 0) {
        throw const NutritionDiaryReadFailure(
          NutritionDiaryReadFailureReason.invalidPage,
        );
      }
      _owner = ownerId;
      _date = date;
      _authSession = _client.auth.currentSession;
      _requireSession(ownerId);
      _snapshot = _readSnapshot(ownerId, date);
    } else if (_owner != ownerId || _date != date) {
      throw const NutritionDiaryReadFailure(
        NutritionDiaryReadFailureReason.invalidPage,
      );
    }
    _requireSession(ownerId);
    final rows = await _snapshot!;
    _requireSession(ownerId);
    if (offset > rows.length) {
      throw const NutritionDiaryReadFailure(
        NutritionDiaryReadFailureReason.invalidPage,
      );
    }
    final end = (offset + limit).clamp(0, rows.length);
    return NutritionDiaryPage(
      rows: List.unmodifiable(rows.sublist(offset, end)),
      isComplete: end == rows.length,
    );
  }

  Future<List<Map<String, Object?>>> _readSnapshot(
    String ownerId,
    String date,
  ) async {
    final response = await _client
        .from('food_log_entries')
        .select(_forReview ? '$_projection,updated_at' : _projection)
        .eq('user_id', ownerId)
        .eq('diary_date', date)
        .order('id', ascending: true)
        .range(0, maxRows - 1)
        .count(CountOption.exact);
    _requireSession(ownerId);
    if (response.count < 0 ||
        response.count > maxRows ||
        response.data.length != response.count) {
      throw const NutritionDiaryReadFailure(
        NutritionDiaryReadFailureReason.invalidPage,
      );
    }
    for (final row in response.data) {
      for (final field in const [
        'quantity_grams',
        'calories_snapshot',
        'carbohydrate_snapshot',
        'protein_snapshot',
        'fat_snapshot',
      ]) {
        if (row[field] is! String) {
          throw const NutritionDiaryReadFailure(
            NutritionDiaryReadFailureReason.invalidRow,
          );
        }
      }
    }
    if (_forReview) {
      _exactCount = response.count;
      _revision = nutritionDayRevision(
        ownerId,
        date,
        response.count,
        response.data,
      );
      _observed = DateTime.now().toUtc();
    }
    // Retain decimal text. The reader validates every saved value, owner/date
    // and duplicate ID before publishing a day; no catalog recomputation.
    return List.unmodifiable([
      for (final row in response.data)
        Map<String, Object?>.unmodifiable(
          _forReview
              ? (Map<String, Object?>.of(row)..remove('updated_at'))
              : row,
        ),
    ]);
  }

  void _requireSession(String ownerId) {
    final current = _client.auth.currentSession;
    if (current == null ||
        current.user.id != ownerId ||
        !identical(current, _authSession)) {
      throw const NutritionDiaryReadFailure(
        NutritionDiaryReadFailureReason.sessionChanged,
      );
    }
  }
}

/// Fingerprint of the observed row versions and saved values, not a server
/// transaction ID. The exact empty response has its own owner/day fingerprint.
String nutritionDayRevision(
  String owner,
  String date,
  int count,
  List<Map<String, Object?>> rows,
) {
  if (count != rows.length || count > SupabaseNutritionDiarySource.maxRows) {
    throw StateError('Incomplete diary snapshot.');
  }
  final versions = <Object>[];
  for (final row in rows) {
    final updated = row['updated_at'];
    if (row['user_id'] != owner ||
        row['diary_date'] != date ||
        updated is! String ||
        !(DateTime.tryParse(updated)?.isUtc ?? false)) {
      throw StateError('Diary version unavailable.');
    }
    versions.add({for (final key in row.keys.toList()..sort()) key: row[key]});
  }
  return 'm1-content-v1:${sha256.convert(utf8.encode(jsonEncode([owner, date, count, versions])))}';
}
