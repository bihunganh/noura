import 'package:supabase_flutter/supabase_flutter.dart';
import '../../food_logging/domain/food_diary.dart';
import '../../nutrition_diary/domain/nutrition_food.dart';
import '../application/food_action.dart';

/// This is a proposed RPC contract. It is not enabled by ordinary bootstrap.
final class SupabaseFoodProofGateway implements FoodRecoveryGateway {
  SupabaseFoodProofGateway(this.client, this.owner, this.current)
    : session = client.auth.currentSession;
  final SupabaseClient client;
  final Session? session;
  final String owner;
  final bool Function() current;
  void _check() {
    if (!current() ||
        session == null ||
        session!.user.id != owner ||
        !identical(session, client.auth.currentSession)) {
      throw StateError('Session changed');
    }
  }

  Future<Map<String, dynamic>> _call(
    String mode,
    NutritionLogCommand c, [
    String? proof,
  ]) async {
    _check();
    if (!c.assistant || c.kind != 'catalog' || c.portionId != null) {
      throw const FormatException();
    }
    final value = await client
        .rpc(
          'm5_food_action_v1',
          params: {
            'p_mode': mode,
            'p_key': c.key,
            'p_food': c.foodId,
            'p_day': c.date,
            'p_grams': c.grams.decimal,
            'p_meal': c.mealNumber?.toString() ?? 'snack',
            'p_challenge': proof,
            'p_offset_minutes': DateTime.now().timeZoneOffset.inMinutes,
          },
        )
        .retry(enabled: false)
        .setHeader('Authorization', 'Bearer ${session!.accessToken}');
    _check();
    if (value is! Map<String, dynamic> || value['key'] != c.key) {
      throw const FormatException();
    }
    return value;
  }

  @override
  Future<FoodProof> preview(NutritionLogCommand c) async {
    final r = await _call('preview', c);
    if (r['status'] != 'preview' ||
        r['food'] != c.foodId ||
        r['name'] != c.foodName ||
        r['day'] != c.date ||
        r['meal'] != (c.mealNumber?.toString() ?? 'snack') ||
        r['grams'] != c.grams.decimal) {
      throw const FormatException();
    }
    return FoodProof(
      c,
      FoodNutrition(Map<String, String>.from(r['nutrients'] as Map)),
      DateTime.parse(r['expires'] as String),
      nutritionId(r['challenge']),
      NutritionFoodSource(
        type: 'usda_fdc',
        reference: r['source'] as String,
        version: r['version'] as String,
        preparation: r['preparation'] as String,
        attribution: r['attribution'] as String,
      ),
    );
  }

  @override
  Future<NutritionLogReceipt> execute(FoodProof ticket) async {
    try {
      final r = decodeFoodRecovery(
        ticket.command,
        await _call('confirm', ticket.command, ticket.challenge),
        confirmation: true,
      );
      return r.receipt!;
    } on PostgrestException catch (e) {
      throw FoodSubmitFailure(foodSubmitIssueForCode(e.code));
    } on FormatException {
      throw const FoodSubmitFailure(FoodSubmitIssue.receipt);
    } on StateError {
      throw const FoodSubmitFailure(FoodSubmitIssue.stale);
    }
  }

  @override
  Future<FoodRecovery> resolve(
    NutritionLogCommand c, {
    required bool closeExpired,
  }) async => decodeFoodRecovery(
    c,
    await _call(closeExpired ? 'close_expired' : 'lookup', c),
  );
  @override
  Future<NutritionLogReceipt?> lookup(NutritionLogCommand c) async =>
      (await resolve(c, closeExpired: false)).receipt;
}

FoodSubmitIssue foodSubmitIssueForCode(String? code) => switch (code) {
  '42501' || '28000' || 'PGRST301' => FoodSubmitIssue.access,
  '23505' || 'PT409' => FoodSubmitIssue.conflict,
  '22023' || '23514' => FoodSubmitIssue.rejectedInput,
  '55000' => FoodSubmitIssue.receipt,
  '57014' => FoodSubmitIssue.timeout,
  _ => FoodSubmitIssue.transport,
};

/// Bind every terminal outcome to the frozen command, including its civil date.
FoodRecovery decodeFoodRecovery(
  NutritionLogCommand c,
  Map<String, dynamic> r, {
  bool confirmation = false,
}) {
  if (!c.assistant ||
      c.kind != 'catalog' ||
      c.portionId != null ||
      r['key'] != c.key ||
      r['food'] != c.foodId ||
      r['day'] != c.date ||
      r['grams'] != c.grams.decimal ||
      r['meal'] != (c.mealNumber?.toString() ?? 'snack')) {
    throw const FormatException('Mismatched command');
  }
  if (!confirmation && r.length == 6) {
    return switch (r['status']) {
      'unknown' => const FoodRecovery.unknown(),
      'expired_unapplied' => const FoodRecovery.expired(),
      'closed_unapplied' => const FoodRecovery.closed(),
      _ => throw const FormatException('Unknown receipt state'),
    };
  }
  if (r.length != 9 ||
      r['status'] != 'applied' ||
      r['replayed'] is! bool ||
      (!confirmation && r['replayed'] != true) ||
      r['result_version'] is! int ||
      r['result_version'] != 1) {
    throw const FormatException('Receipt unavailable');
  }
  return FoodRecovery.applied(
    NutritionLogReceipt(
      nutritionId(r['resource_id']),
      1,
      r['replayed'] as bool,
    ),
  );
}
