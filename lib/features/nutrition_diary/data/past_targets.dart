import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../../progress_review/domain/nutrition_adherence.dart';
import '../application/daily_goal_provider.dart';

final pastTargetsProvider = Provider<PastTargets?>((_) => null);

class PastTargets {
  PastTargets(this.client);
  final SupabaseClient client;

  Future<Object?> _call(
    String owner,
    String name,
    Map<String, dynamic> params,
  ) async {
    final session = client.auth.currentSession;
    if (session == null || session.user.id != owner) {
      throw StateError('Changed session');
    }
    final result = await client
        .rpc(name, params: {'p_owner': owner, ...params})
        .retry(enabled: false)
        .setHeader('Authorization', 'Bearer ${session.accessToken}');
    if (!identical(session, client.auth.currentSession)) {
      throw StateError('Changed session');
    }
    return result;
  }

  Future<Map<String, dynamic>> _window(
    String owner,
    String first,
    String last,
  ) async {
    final w =
        await _call(owner, 'noura_target_window', {
              'p_from': first,
              'p_to': last,
            })
            as Map<String, dynamic>;
    if (w['owner'] != owner || w['from'] != first || w['to'] != last) {
      throw StateError('Wrong range');
    }
    for (final row in (w['past'] as List).cast<Map<String, dynamic>>()) {
      final goal = DailyGoal.past(owner, row);
      if (goal.date.compareTo(first) < 0 || goal.date.compareTo(last) > 0) {
        throw StateError('Wrong day');
      }
    }
    return w;
  }

  Future<GoalHistory> history(String owner, String last, int days) async {
    if (days < 1 || days > 31) throw RangeError.range(days, 1, 31);
    final first = DateTime.parse(
      '${last}T00:00:00Z',
    ).subtract(Duration(days: days - 1)).toIso8601String().substring(0, 10);
    final w = await _window(owner, first, last);
    return GoalHistory(
      owner,
      DateTime.parse(w['observed'] as String),
      (w['base'] as List).cast<Map<String, dynamic>>(),
      past: (w['past'] as List).cast<Map<String, dynamic>>(),
    );
  }

  Future<List<dynamic>> preview(
    String owner,
    String first,
    String last,
  ) async => (await _window(owner, first, last))['past'] as List;

  Future<void> save(
    String owner,
    String first,
    String last,
    List<dynamic> previous,
    int? kcal,
    int? protein,
  ) async {
    try {
      final result = await _call(owner, 'noura_set_past_targets', {
        'p_from': first,
        'p_to': last,
        'p_expected': previous,
        'p_clear': kcal == null,
        'p_kcal': kcal,
        'p_protein': protein,
      });
      final count =
          DateTime.parse(
            '${last}T00:00Z',
          ).difference(DateTime.parse('${first}T00:00Z')).inDays +
          1;
      if (result != (kcal == null ? previous.length : count)) {
        throw StateError('Incomplete receipt');
      }
    } on PostgrestException catch (e) {
      if (e.code == '40001') throw GoalRevisionConflict();
      rethrow;
    }
  }
}
