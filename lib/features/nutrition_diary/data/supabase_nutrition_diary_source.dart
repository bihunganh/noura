import 'dart:async';
import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:http/http.dart' as http;
import 'package:supabase_flutter/supabase_flutter.dart';

import '../domain/nutrition_diary_read.dart';
import 'nutrition_diary_reader.dart';
import 'saved_meal_writer.dart';

/// One source per controller load. Logical pages share one complete HTTP
/// response, so concurrent edits cannot mix different remote page versions.
/// A server row cap or missing exact count fails closed, never a partial total.
final class SupabaseNutritionDiarySource
    implements NutritionDiaryPageSource, SavedMealSource {
  @override
  SavedMealWriter get mealWriter => SupabaseMealWriter(_client);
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

  /// One authenticated, exact-count response supplies the days of one Review
  /// lease. Empty days are materialized only after the full response is checked.
  Future<Map<String, SupabaseNutritionDiarySource>> captureReviewWindow({
    required String owner,
    required String first,
    required String last,
    required void Function() requireCurrent,
    Duration attemptTimeout = const Duration(seconds: 6),
  }) => _captureWindow(
    owner: owner,
    first: first,
    last: last,
    requireCurrent: requireCurrent,
    attemptTimeout: attemptTimeout,
  );

  /// Only the missing days of the energy chart. The selected day is already
  /// validated by the diary controller. Do not re-fetch it or cache across views.
  Future<Map<String, SupabaseNutritionDiarySource>> captureWeek({
    required String owner,
    required String first,
    required String last,
    required String selected,
    required void Function() requireCurrent,
  }) => _captureWindow(
    owner: owner,
    first: first,
    last: last,
    requireCurrent: requireCurrent,
    attemptTimeout: const Duration(seconds: 6),
    skip: selected,
  );

  Future<Map<String, SupabaseNutritionDiarySource>> _captureWindow({
    required String owner,
    required String first,
    required String last,
    required void Function() requireCurrent,
    required Duration attemptTimeout,
    String? skip,
  }) async {
    validateNutritionDiaryReadDate(first);
    validateNutritionDiaryReadDate(last);
    final start = DateTime.parse('${first}T00:00:00Z');
    final end = DateTime.parse('${last}T00:00:00Z');
    final days = end.difference(start).inDays + 1;
    if (days < 1 || days > 31 || _snapshot != null) {
      throw StateError('Invalid review window.');
    }
    final login = _client.auth.currentSession;
    void guard() {
      requireCurrent();
      if (login == null ||
          login.user.id != owner ||
          !identical(_client.auth.currentSession, login)) {
        throw const NutritionDiaryReadFailure(
          NutritionDiaryReadFailureReason.sessionChanged,
        );
      }
    }

    final byDate = {
      for (var n = 0; n < days; n++)
        start.add(Duration(days: n)).toIso8601String().split('T').first:
            <Map<String, Object?>>[],
    };
    if (skip != null) {
      validateNutritionDiaryReadDate(skip);
      if (days > 7) throw StateError('Invalid diary week');
      byDate.remove(skip);
      if (byDate.isEmpty) return const {};
    }
    final dates = byDate.keys.toList();
    final loaded = <String, DateTime>{};
    var retryLeft = true;
    Future<void> fetch(int from, int to) async {
      guard();
      final abort = Completer<void>();
      final PostgrestResponse<PostgrestList> response;
      try {
        var query = _client
            .from('food_log_entries')
            .select(skip == null ? '$_projection,updated_at' : _projection)
            .eq('user_id', owner)
            .gte('diary_date', dates[from])
            .lte('diary_date', dates[to]);
        if (skip != null &&
            skip.compareTo(dates[from]) > 0 &&
            skip.compareTo(dates[to]) < 0) {
          query = query.neq('diary_date', skip);
        }
        response = await query
            .order('diary_date')
            .order('id')
            .range(0, maxRows - 1)
            .count(CountOption.exact)
            .retry(enabled: false)
            .abortSignal(abort.future)
            .timeout(
              attemptTimeout,
              onTimeout: () {
                abort.complete();
                throw TimeoutException('Review read timed out');
              },
            );
      } catch (error) {
        guard();
        final transient =
            error is TimeoutException ||
            error is http.ClientException ||
            (error is PostgrestException &&
                const {'502', '503', '504'}.contains(error.code));
        if (!transient || !retryLeft) rethrow;
        retryLeft = false;
        await Future<void>.delayed(const Duration(milliseconds: 200));
        guard();
        return fetch(from, to);
      }
      guard();
      if (response.count > response.data.length &&
          from < to &&
          response.data.length >= 1000) {
        // A server cap can be lower than the requested range. Discard the
        // incomplete result entirely and read non-overlapping date partitions.
        final mid = (from + to) ~/ 2;
        await fetch(from, mid);
        await fetch(mid + 1, to);
        return;
      }
      _validateRows(response);
      final observed = DateTime.now().toUtc();
      for (var i = from; i <= to; i++) {
        loaded[dates[i]] = observed;
      }
      for (final row in response.data) {
        final day = row['diary_date'];
        if (day is! String ||
            !byDate.containsKey(day) ||
            day.compareTo(dates[from]) < 0 ||
            day.compareTo(dates[to]) > 0 ||
            row['user_id'] != owner) {
          throw const NutritionDiaryReadFailure(
            NutritionDiaryReadFailureReason.invalidRow,
          );
        }
        byDate[day]!.add(row);
      }
    }

    await fetch(0, dates.length - 1);
    guard();
    final result = <String, SupabaseNutritionDiarySource>{};
    for (final entry in byDate.entries) {
      final rows = entry.value;
      final snapshot = List<Map<String, Object?>>.unmodifiable([
        for (final row in rows)
          Map<String, Object?>.unmodifiable(
            Map<String, Object?>.of(row)..remove('updated_at'),
          ),
      ]);
      final source = SupabaseNutritionDiarySource(_client)
        .._authSession = login
        .._owner = owner
        .._date = entry.key
        .._snapshot = Future.value(snapshot);
      if (skip == null) {
        source
          .._forReview = true
          .._exactCount = rows.length
          .._observed = loaded[entry.key]!
          .._revision = nutritionDayRevision(
            owner,
            entry.key,
            rows.length,
            rows,
          );
      }
      result[entry.key] = source;
    }
    return Map.unmodifiable(result);
  }

  static void _validateRows(PostgrestResponse<PostgrestList> response) {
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
  }

  /// Capture a fresh single day or one seeded by the checked Review window.
  Future<
    ({int count, String revision, DateTime observed, bool Function() current})
  >
  captureDay(String owner, String date) async {
    if (_snapshot != null &&
        (!_forReview || _owner != owner || _date != date)) {
      throw StateError('Day source already used.');
    }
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
        .select(
          _forReview
              ? '$_projection,updated_at'
              : '$_projection,source_kind_snapshot,source_reference_snapshot,'
                    'source_version_snapshot,version',
        )
        .eq('user_id', ownerId)
        .eq('diary_date', date)
        .order('id', ascending: true)
        .range(0, maxRows - 1)
        .count(CountOption.exact);
    _requireSession(ownerId);
    _validateRows(response);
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
