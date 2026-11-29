import '../domain/nutrition_diary_read.dart';

/// Create once per authenticated generation and reuse until the next auth
/// transition. On sign-out expose null. On re-entry create a new identity,
/// including when the owner returns to the same account after a switch.
final class NutritionDiarySession {
  NutritionDiarySession(this.ownerId);

  final String ownerId;
  final Object _authGeneration = Object();
}

/// Returns the current authenticated generation, or null when signed out.
typedef CurrentNutritionDiarySession = NutritionDiarySession? Function();

final class NutritionDiaryPage {
  const NutritionDiaryPage({required this.rows, required this.isComplete});

  final List<Map<String, Object?>> rows;
  final bool isComplete;
}

abstract interface class NutritionDiaryPageSource {
  /// Reads up to [limit] rows starting at [offset] in stable order for this
  /// owner and date. A short page alone does not establish completion.
  /// An incomplete page must make progress. The adapter is responsible for
  /// transport consistency across requests, which do not form a transaction.
  /// Preserve decimal tokens as strings when the reader must check their
  /// original notation and precision. Decoded numbers lose that information.
  Future<NutritionDiaryPage> readPage({
    required String ownerId,
    required String date,
    required int offset,
    required int limit,
  });
}

enum NutritionDiaryReadFailureReason {
  invalidDate,
  sessionChanged,
  sourceFailed,
  invalidRow,
  invalidPage,
  pageLimit,
}

final class NutritionDiaryReadFailure implements Exception {
  const NutritionDiaryReadFailure(this.reason);

  final NutritionDiaryReadFailureReason reason;

  @override
  String toString() => 'Nutrition diary read failed (${reason.name}).';
}

final class NutritionDiaryReader {
  const NutritionDiaryReader({
    required this.source,
    required this.currentSession,
  });

  static const pageSize = 100;
  static const maxPages = 20;

  final NutritionDiaryPageSource source;
  final CurrentNutritionDiarySession currentSession;

  Future<NutritionDiaryDay> readDay({
    required NutritionDiarySession session,
    required String date,
  }) async {
    _requireSession(session);
    try {
      validateNutritionDiaryReadDate(date);
    } on FormatException {
      throw const NutritionDiaryReadFailure(
        NutritionDiaryReadFailureReason.invalidDate,
      );
    }

    final snapshots = <NutritionDiarySnapshot>[];
    final ids = <String>{};
    for (var pageIndex = 0; pageIndex < maxPages; pageIndex++) {
      _requireSession(session);
      final NutritionDiaryPage page;
      try {
        page = await source.readPage(
          ownerId: session.ownerId,
          date: date,
          offset: snapshots.length,
          limit: pageSize,
        );
      } catch (_) {
        _requireSession(session);
        throw const NutritionDiaryReadFailure(
          NutritionDiaryReadFailureReason.sourceFailed,
        );
      }
      _requireSession(session);

      if (page.rows.length > pageSize ||
          (page.rows.isEmpty && !page.isComplete)) {
        throw const NutritionDiaryReadFailure(
          NutritionDiaryReadFailureReason.invalidPage,
        );
      }
      for (final row in page.rows) {
        final NutritionDiarySnapshot snapshot;
        try {
          snapshot = NutritionDiarySnapshot.fromRow(row);
        } on FormatException {
          throw const NutritionDiaryReadFailure(
            NutritionDiaryReadFailureReason.invalidRow,
          );
        }
        if (snapshot.ownerId != session.ownerId || snapshot.date != date) {
          throw const NutritionDiaryReadFailure(
            NutritionDiaryReadFailureReason.invalidRow,
          );
        }
        if (!ids.add(snapshot.id)) {
          throw const NutritionDiaryReadFailure(
            NutritionDiaryReadFailureReason.invalidPage,
          );
        }
        snapshots.add(snapshot);
      }
      if (page.isComplete) {
        final day = NutritionDiaryDay.fromSnapshots(date, snapshots);
        _requireSession(session);
        return day;
      }
    }
    throw const NutritionDiaryReadFailure(
      NutritionDiaryReadFailureReason.pageLimit,
    );
  }

  void _requireSession(NutritionDiarySession requested) {
    final NutritionDiarySession? current;
    try {
      current = currentSession();
    } catch (_) {
      throw const NutritionDiaryReadFailure(
        NutritionDiaryReadFailureReason.sessionChanged,
      );
    }
    if (!identical(current?._authGeneration, requested._authGeneration) ||
        current?.ownerId != requested.ownerId ||
        requested.ownerId.length > 72 ||
        requested.ownerId.runes.length > 36 ||
        requested.ownerId.trim().isEmpty) {
      throw const NutritionDiaryReadFailure(
        NutritionDiaryReadFailureReason.sessionChanged,
      );
    }
  }
}
